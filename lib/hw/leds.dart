import 'firmware.dart';
import 'raw.dart';

// The lights follow Intel's published "WMI Interface for Intel NUC"
// specification: seven numbered firmware methods, four command bytes in, a
// status byte and three data bytes out. Method names differ between
// firmware versions, so Ember finds them by their number.
//
// Where the firmware of the NUC 11 Enthusiast does something else, its own
// code decides: docs/hardware.md says what was read there, `SimHw` does the
// same, and test/firmware_test.dart holds the two together.

/// Firmware method numbers.
abstract final class LedMethod {
  static const query = 3, get = 4, setIndicator = 5, setItem = 6;
  static const save = 7, version = 9;
}

const _zoneNames = [
  'Power button',
  'Drive light',
  'Skull',
  'Skull eyes',
  'Front light 1',
  'Front light 2',
  'Front light 3',
];

String zoneName(int type) =>
    type < _zoneNames.length ? _zoneNames[type] : 'Light ${type + 1}';

enum ColorKind { blueAmber, blueWhite, rgb, single }

/// What a light can be told to show.
abstract final class Indicator {
  static const powerState = 0,
      drive = 1,
      network = 2,
      wifi = 3,
      software = 4,
      powerLimit = 5,
      off = 6;

  static const names = [
    'Power state',
    'Drive activity',
    'Network activity',
    'Wi-Fi activity',
    'Always on',
    'Power limit',
    'Off',
  ];

  static const notes = [
    'Follows whether the computer is on, asleep or in standby',
    'Flickers as the drives read and write',
    'Flickers with wired network traffic',
    'Flickers with Wi-Fi traffic',
    'Stays lit in the colour and style you pick',
    'Shows how hard the processor is allowed to run',
    'This light stays dark',
  ];

  static String name(int i) => i < names.length ? names[i] : 'Mode $i';
}

enum ItemKind {
  brightness,
  behavior,
  frequency,
  red,
  green,
  blue,
  dualColor,
  driveBehavior,
  networkPort,
  limitScheme;

  /// One of a few named choices; the others are plain numbers.
  bool get isChoice => switch (this) {
    behavior ||
    dualColor ||
    driveBehavior ||
    networkPort ||
    limitScheme => true,
    _ => false,
  };
}

/// One setting of a light: its firmware number, what it is, and which
/// power state it belongs to (empty when there is only one).
class ItemSpec {
  final int index;
  final ItemKind kind;
  final String group;
  const ItemSpec(this.index, this.kind, [this.group = '']);
}

const behaviorNames = ['Solid', 'Breathing', 'Pulsing', 'Strobing'];
const driveBehaviorNames = ['Lights on activity', 'Dims on activity'];
const networkPortNames = ['Port 1', 'Port 2', 'Both ports'];
const limitSchemeNames = ['Green to red', 'One colour'];

List<ItemSpec> _colorItems(int first, ColorKind color, String group) =>
    switch (color) {
      ColorKind.rgb => [
        ItemSpec(first, ItemKind.red, group),
        ItemSpec(first + 1, ItemKind.green, group),
        ItemSpec(first + 2, ItemKind.blue, group),
      ],
      ColorKind.blueAmber ||
      ColorKind.blueWhite => [ItemSpec(first, ItemKind.dualColor, group)],
      ColorKind.single => const [],
    };

/// Every setting the specification gives [indicator] on a light of [color].
/// The firmware then says which of them this light really has.
List<ItemSpec> itemsFor(int indicator, ColorKind color) {
  switch (indicator) {
    case Indicator.powerState:
      return [
        for (final (base, group) in const [
          (0, 'When on'),
          (6, 'When asleep'),
          (12, 'In standby'),
        ]) ...[
          ItemSpec(base, ItemKind.brightness, group),
          ItemSpec(base + 1, ItemKind.behavior, group),
          ItemSpec(base + 2, ItemKind.frequency, group),
          ..._colorItems(base + 3, color, group),
        ],
      ];
    case Indicator.drive:
      return [
        const ItemSpec(0, ItemKind.brightness),
        ..._colorItems(1, color, ''),
        const ItemSpec(4, ItemKind.driveBehavior),
      ];
    case Indicator.network:
      return [
        const ItemSpec(0, ItemKind.networkPort),
        const ItemSpec(1, ItemKind.brightness),
        ..._colorItems(2, color, ''),
      ];
    case Indicator.wifi:
      return [
        const ItemSpec(0, ItemKind.brightness),
        ..._colorItems(1, color, ''),
      ];
    case Indicator.software:
      return [
        const ItemSpec(0, ItemKind.brightness),
        const ItemSpec(1, ItemKind.behavior),
        const ItemSpec(2, ItemKind.frequency),
        ..._colorItems(3, color, ''),
      ];
    case Indicator.powerLimit:
      return [
        const ItemSpec(0, ItemKind.limitScheme),
        const ItemSpec(1, ItemKind.brightness),
        ..._colorItems(2, color, ''),
      ];
    default:
      return const [];
  }
}

/// The range the specification gives a setting.
(int, int) itemRange(ItemKind kind) => switch (kind) {
  ItemKind.brightness => (0, 100),
  ItemKind.behavior => (0, 3),
  ItemKind.frequency => (1, 10),
  ItemKind.red || ItemKind.green || ItemKind.blue => (0, 255),
  ItemKind.dualColor => (0, 1),
  ItemKind.driveBehavior => (0, 1),
  ItemKind.networkPort => (0, 2),
  ItemKind.limitScheme => (0, 1),
};

/// One light, as the firmware describes it now.
class LedZone {
  final int type;
  final ColorKind color;

  /// Bit per indicator this light can show.
  final int indicators;

  /// What it shows now; null when the firmware would not say, or its answer
  /// made no sense.
  final int? indicator;

  /// The firmware's own byte for that, kept for the hardware report; null
  /// when it would not say.
  final int? rawIndicator;

  /// How that byte was read.
  final IndicatorCoding coding;

  /// The settings the firmware lists for what the light shows now.
  final List<ItemSpec> items;

  /// Their values, by firmware number. One the firmware lists and would not
  /// read out has none: see [_readLook].
  final Map<int, int> values;

  const LedZone({
    required this.type,
    required this.color,
    required this.indicators,
    required this.indicator,
    required this.rawIndicator,
    required this.coding,
    required this.items,
    required this.values,
  });

  String get name => zoneName(type);

  List<int> get choices => [
    for (var i = 0; i < 7; i++)
      if (indicators & (1 << i) != 0) i,
  ];

  /// The value of the first setting of [kind]: for a light that follows
  /// the power state, that is its look while the computer is on.
  int? first(ItemKind kind) {
    for (final item in items) {
      if (item.kind == kind) return values[item.index];
    }
    return null;
  }

  /// Whether the light is doing anything at all while the computer is on.
  bool get lit =>
      indicator != null &&
      indicator != Indicator.off &&
      (first(ItemKind.brightness) ?? 100) > 0 &&
      (greenToRed || rgb != 0);

  /// Whether the light goes from green to red by itself, whatever colour is
  /// set.
  bool get greenToRed =>
      indicator == Indicator.powerLimit &&
      (first(ItemKind.limitScheme) ?? 0) == 0;

  /// The lit colour as 0xRRGGBB for the first power state, if it has one.
  int? get rgb {
    final r = first(ItemKind.red), g = first(ItemKind.green);
    final b = first(ItemKind.blue);
    if (r == null || g == null || b == null) return null;
    return (r << 16) | (g << 8) | b;
  }
}

/// How to reach the lights on this firmware: method number to method name.
typedef LedLink = Map<int, String>;

class LedState {
  final LedLink link;
  final List<LedZone> zones;

  /// The specification version the firmware says it follows, e.g. 0x0126.
  final int? version;

  /// How this firmware names the indicator a light is showing.
  final IndicatorCoding coding;

  /// Why there is nothing to show, when there is nothing to show.
  final String? problem;
  const LedState({
    this.link = const {},
    this.zones = const [],
    this.version,
    this.coding = IndicatorCoding.number,
    this.problem,
  });

  /// Whether the lights' own answers settle [coding], or it is the
  /// specification's reading taken on trust.
  bool get codingProven => zones.any(
    (zone) =>
        zone.rawIndicator != null && codingProof(zone.rawIndicator!) != null,
  );
}

LedLink findLedMethods(List<WmiMethod> methods) => {
  for (final method in methods)
    if (method.id >= LedMethod.query && method.id <= LedMethod.version)
      method.id: method.name,
};

String _need(LedLink link, int id) {
  final name = link[id];
  if (name == null) {
    throw const HwException('This firmware does not offer that light function');
  }
  return name;
}

ColorKind _colorKind(int bitmap) {
  if (bitmap & 4 != 0) return ColorKind.rgb;
  if (bitmap & 1 != 0) return ColorKind.blueAmber;
  if (bitmap & 2 != 0) return ColorKind.blueWhite;
  return ColorKind.single;
}

/// How the firmware answers "which indicator is this light showing".
///
/// Intel's specification gives the indicator's number, the same number that
/// selects it, and that is what Ember expects. A firmware that answers with
/// the indicator's bit instead, as it lists the choices, is recognised from
/// its answers.
enum IndicatorCoding { number, bit }

/// What one answer proves about the coding. 0, 3, 5 and 6 can only be
/// numbers and 8, 16, 32 and 64 only bits; 1, 2 and 4 read either way, and
/// anything else is no indicator at all.
IndicatorCoding? codingProof(int raw) => switch (raw) {
  0 || 3 || 5 || 6 => IndicatorCoding.number,
  8 || 16 || 32 || 64 => IndicatorCoding.bit,
  _ => null,
};

/// The coding that fits what every light answered. When the answers settle
/// nothing, or contradict each other, it is [known] (what an earlier change
/// proved), or else the specification's plain number.
IndicatorCoding inferCoding(Iterable<int> raws, [IndicatorCoding? known]) {
  var number = false, bit = false;
  for (final raw in raws) {
    final proof = codingProof(raw);
    if (proof == IndicatorCoding.number) number = true;
    if (proof == IndicatorCoding.bit) bit = true;
  }
  if (number != bit) {
    return number ? IndicatorCoding.number : IndicatorCoding.bit;
  }
  return known ?? IndicatorCoding.number;
}

/// The coding shown by a light's answer after it was told to show [asked].
/// An answer that moved to exactly what one reading predicts proves that
/// reading: the number and the bit of an indicator are never the same byte.
IndicatorCoding codingAfterChange(
  int? before,
  int after,
  int asked,
  IndicatorCoding assumed,
) {
  final proof = codingProof(after);
  if (proof != null) return proof;
  if (after != before) {
    if (after == asked) return IndicatorCoding.number;
    if (after == 1 << asked) return IndicatorCoding.bit;
  }
  return assumed;
}

/// The indicator an answer names, or null when it names none this light
/// has.
int? decodeIndicator(int raw, int supported, IndicatorCoding coding) {
  final int index;
  if (coding == IndicatorCoding.bit) {
    if (raw <= 0 || raw & (raw - 1) != 0) return null;
    index = raw.bitLength - 1;
  } else {
    index = raw;
  }
  if (index < 0 || index > 6 || supported & (1 << index) == 0) return null;
  return index;
}

/// The light's answer to "what are you showing", or null when the firmware
/// refuses to say.
int? _showing(RawHw hw, LedLink link, int type) {
  try {
    return firmwareData(hw, _need(link, LedMethod.get), [0, type])[0];
  } on FirmwareRefusal {
    return null;
  }
}

/// What the firmware lists about its lights, as one number; nothing when it
/// refuses. A light it will not describe is still there, with nothing to set.
int _listed(RawHw hw, LedLink link, List<int> question) {
  try {
    return littleEndian(
      firmwareData(hw, _need(link, LedMethod.query), question),
    );
  } on FirmwareRefusal {
    return 0;
  }
}

/// Reads a light that answered [raw] to "what are you showing": that, and
/// the settings the firmware lists for it.
///
/// A firmware can list a setting and refuse to read it out. That is no
/// reason to lose the light: the setting is there without a value. The NUC
/// 11 Enthusiast refuses in two cases. A choice such as the style is an
/// error until it has been made once. And the brightness of a light that is
/// always on can be neither read nor set there, although it is listed.
LedZone _readLook(
  RawHw hw,
  LedLink link, {
  required int type,
  required ColorKind color,
  required int indicators,
  required int? raw,
  required IndicatorCoding coding,
}) {
  final get = _need(link, LedMethod.get);
  final indicator = raw == null
      ? null
      : decodeIndicator(raw, indicators, coding);
  final items = <ItemSpec>[];
  final values = <int, int>{};
  if (indicator != null && indicator != Indicator.off) {
    final has = _listed(hw, link, [3, type, indicator]);
    for (final item in itemsFor(indicator, color)) {
      if (has & (1 << item.index) == 0) continue;
      items.add(item);
      try {
        final question = [1, type, indicator, item.index];
        values[item.index] = firmwareData(hw, get, question)[0];
      } on FirmwareRefusal {
        // Listed, with no value.
      }
    }
  }
  return LedZone(
    type: type,
    color: color,
    indicators: indicators,
    indicator: indicator,
    rawIndicator: raw,
    coding: coding,
    items: items,
    values: values,
  );
}

/// Reads every light. Never throws: a computer without the interface gives
/// a state with a [LedState.problem]. [known] is the coding an earlier
/// change proved, for when the answers themselves settle nothing.
LedState readLeds(RawHw hw, IndicatorCoding? known) {
  final LedLink link;
  try {
    link = findLedMethods(hw.wmiMethods());
  } on HwException catch (error) {
    return LedState(problem: error.message);
  }
  if (!link.containsKey(LedMethod.query) || !link.containsKey(LedMethod.get)) {
    return LedState(
      link: link,
      problem: 'The firmware here does not list the light functions',
    );
  }
  try {
    final types = littleEndian(firmwareData(hw, link[LedMethod.query]!, [0]));
    final showing = {
      for (var type = 0; type < 24; type++)
        if (types & (1 << type) != 0) type: _showing(hw, link, type),
    };
    final coding = inferCoding(showing.values.nonNulls, known);
    final zones = [
      for (final MapEntry(key: type, value: raw) in showing.entries)
        _readLook(
          hw,
          link,
          type: type,
          color: _colorKind(_listed(hw, link, [1, type])),
          indicators: _listed(hw, link, [2, type]) & 0x7f,
          raw: raw,
          coding: coding,
        ),
    ];
    int? version;
    final versionMethod = link[LedMethod.version];
    if (versionMethod != null) {
      final answer = firmwareTry(hw, versionMethod, [1, 0, 0, 0]);
      if (answer != null && answer.length >= 3 && answer[0] == 0) {
        version = answer[1] | (answer[2] << 8);
      }
    }
    return LedState(link: link, zones: zones, version: version, coding: coding);
  } on HwException catch (error) {
    return LedState(link: link, problem: error.toString());
  }
}

String _byte(int raw) => '0x${raw.toRadixString(16).padLeft(2, '0')}';

/// Switches what a light shows, then asks the light what it shows.
///
/// The request is (methods, the light as it was last read, indicator). The
/// light's answer after the switch is read by the coding it proves, so a
/// firmware that answers the other way from what Ember took on trust is
/// understood here, and the returned light carries that coding.
LedZone setIndicator(RawHw hw, (LedLink, LedZone, int) request) {
  final (link, zone, indicator) = request;
  firmwareData(hw, _need(link, LedMethod.setIndicator), [zone.type, indicator]);
  final raw = _showing(hw, link, zone.type);
  final now = _readLook(
    hw,
    link,
    type: zone.type,
    color: zone.color,
    indicators: zone.indicators,
    raw: raw,
    coding: raw == null
        ? zone.coding
        : codingAfterChange(zone.rawIndicator, raw, indicator, zone.coding),
  );
  if (now.indicator != indicator) {
    final asked = Indicator.name(indicator);
    throw HwException(
      raw == null
          ? 'The firmware said yes to $asked, but then would not say what '
                '${zone.name} shows'
          : now.indicator == null
          ? 'The firmware said yes to $asked, but ${zone.name} then gave '
                'an answer Ember cannot read: ${_byte(raw)}'
          : 'The firmware said yes to $asked, but ${zone.name} still '
                'reports ${Indicator.name(now.indicator!)}. Its answer was '
                '${_byte(raw)}',
    );
  }
  // A choice that was never made gets its first option, Solid for a style,
  // so that the light really does what it was just told to show. It shows
  // that whether or not this goes through, and the choice stays open.
  final open = {
    for (final item in now.items)
      if (item.kind.isChoice && !now.values.containsKey(item.index))
        item.index: 0,
  };
  try {
    return _send(hw, link, now, open);
  } on HwException {
    return now;
  }
}

/// Switches what several lights show, each whether or not the one before it
/// followed, and says which did not. The request is (methods, the lights
/// with what each should show).
List<LedZone> setIndicators(RawHw hw, (LedLink, List<(LedZone, int)>) request) {
  final (link, wanted) = request;
  final now = <LedZone>[], still = <String>[];
  String? why;
  for (final (zone, indicator) in wanted) {
    try {
      now.add(setIndicator(hw, (link, zone, indicator)));
    } on HwException catch (error) {
      still.add(zone.name);
      why ??= '$error';
    }
  }
  if (why != null) {
    throw HwException('${still.join(', ')} did not follow. $why');
  }
  return now;
}

String _itemName(ItemKind kind) => switch (kind) {
  ItemKind.brightness => 'brightness',
  ItemKind.behavior => 'style',
  ItemKind.frequency => 'speed',
  ItemKind.red => 'red',
  ItemKind.green => 'green',
  ItemKind.blue => 'blue',
  ItemKind.dualColor => 'colour',
  ItemKind.driveBehavior => 'drive activity setting',
  ItemKind.networkPort => 'network port',
  ItemKind.limitScheme => 'colour scheme',
};

/// The indicator to name when a setting of what [zone] shows is sent: the
/// one it shows, but for a slip in the firmware of the NUC 11 Enthusiast.
/// Blue for front light 3 while it is always on is stored as front light 1's
/// there. A light has one colour for all it shows, so blue sent as Power
/// state's arrives.
int _sentAs(RawHw hw, LedZone zone, int item) =>
    zone.type == 6 &&
        zone.indicator == Indicator.software &&
        zone.color == ColorKind.rgb &&
        item == 5 &&
        (hw.systemInfo()['bios'] ?? '').startsWith('PHTGL579')
    ? Indicator.powerState
    : zone.indicator!;

/// Sends settings of what [zone] shows, then reads each of them back.
LedZone _send(RawHw hw, LedLink link, LedZone zone, Map<int, int> changes) {
  if (changes.isEmpty) return zone;
  final set = _need(link, LedMethod.setItem), get = _need(link, LedMethod.get);
  for (final MapEntry(key: item, :value) in changes.entries) {
    firmwareData(hw, set, [zone.type, _sentAs(hw, zone, item), item, value]);
  }
  for (final MapEntry(key: item, :value) in changes.entries) {
    int? got;
    try {
      got = firmwareData(hw, get, [1, zone.type, zone.indicator!, item])[0];
    } on FirmwareRefusal {
      // Said below: it reads back as nothing.
    }
    if (got != value) {
      final kind = zone.items.firstWhere((i) => i.index == item).kind;
      throw HwException(
        'The firmware said yes, but ${zone.name} reads back '
        '${_itemName(kind)} ${got ?? 'nothing'} where Ember sent $value',
      );
    }
  }
  return LedZone(
    type: zone.type,
    color: zone.color,
    indicators: zone.indicators,
    indicator: zone.indicator,
    rawIndicator: zone.rawIndicator,
    coding: zone.coding,
    items: zone.items,
    values: {...zone.values, ...changes},
  );
}

/// Changes settings of what a light shows, then reads them back. The request
/// is (methods, the light as it was last read, changes). Values outside the
/// specification's range are refused before anything is sent.
LedZone setItems(RawHw hw, (LedLink, LedZone, Map<int, int>) request) {
  final (link, zone, changes) = request;
  final wanted = {...changes};
  for (final MapEntry(:key, :value) in changes.entries) {
    final item = zone.items.where((i) => i.index == key).firstOrNull;
    if (item == null) {
      throw HwException('${zone.name} does not have that setting');
    }
    final (low, high) = itemRange(item.kind);
    if (value < low || value > high) {
      throw HwException('That value is outside what ${zone.name} takes');
    }
    // A style that moves needs a speed to move at.
    if (item.kind == ItemKind.behavior && value != 0) {
      for (final speed in zone.items) {
        if (speed.kind != ItemKind.frequency || speed.group != item.group) {
          continue;
        }
        final (slow, fast) = itemRange(speed.kind);
        final now = zone.values[speed.index] ?? 0;
        if (now < slow || now > fast) {
          wanted.putIfAbsent(speed.index, () => (slow + fast) ~/ 2);
        }
      }
    }
  }
  if (_showing(hw, link, zone.type) != zone.rawIndicator) {
    throw HwException('${zone.name} changed while you were editing it');
  }
  return _send(hw, link, zone, wanted);
}

/// Asks the firmware to keep the lights as they are now across restarts.
void saveLeds(RawHw hw, LedLink link) {
  firmwareData(hw, _need(link, LedMethod.save), [1]);
}
