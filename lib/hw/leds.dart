import 'firmware.dart';
import 'raw.dart';

// The lights follow Intel's published "WMI Interface for Intel NUC"
// specification: seven numbered firmware methods, four command bytes in, a
// status byte and three data bytes out. Method names differ between
// firmware versions, so Ember finds them by their number.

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
  limitScheme,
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

  /// What it shows now; null when the firmware's answer made no sense.
  final int? indicator;

  /// The firmware's own byte for that, kept for the hardware report.
  final int rawIndicator;

  /// How that byte was read.
  final IndicatorCoding coding;

  /// The settings of the current indicator that this light has.
  final List<ItemSpec> items;

  /// Their values, by firmware number.
  final Map<int, int> values;

  const LedZone({
    required this.type,
    required this.color,
    required this.indicators,
    required this.indicator,
    required this.rawIndicator,
    this.coding = IndicatorCoding.number,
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
      (first(ItemKind.brightness) ?? 100) > 0;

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
  bool get codingProven =>
      zones.any((zone) => codingProof(zone.rawIndicator) != null);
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
  int before,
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

int _showing(RawHw hw, LedLink link, int type) =>
    firmwareData(hw, _need(link, LedMethod.get), [0, type])[0];

/// Reads one light. [showing] is its answer to "what are you showing",
/// when the caller has just read it.
LedZone readZone(
  RawHw hw,
  LedLink link,
  int type,
  IndicatorCoding coding, {
  int? showing,
}) {
  final query = _need(link, LedMethod.query), get = _need(link, LedMethod.get);
  final color = _colorKind(firmwareData(hw, query, [1, type])[0]);
  final indicators = firmwareData(hw, query, [2, type])[0] & 0x7f;
  final raw = showing ?? _showing(hw, link, type);
  final indicator = decodeIndicator(raw, indicators, coding);
  var items = const <ItemSpec>[];
  final values = <int, int>{};
  if (indicator != null && indicator != Indicator.off) {
    final has = littleEndian(firmwareData(hw, query, [3, type, indicator]));
    items = [
      for (final item in itemsFor(indicator, color))
        if (has & (1 << item.index) != 0) item,
    ];
    for (final item in items) {
      values[item.index] = firmwareData(hw, get, [
        1,
        type,
        indicator,
        item.index,
      ])[0];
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
    final coding = inferCoding(showing.values, known);
    final zones = [
      for (final MapEntry(key: type, value: raw) in showing.entries)
        readZone(hw, link, type, coding, showing: raw),
    ];
    int? version;
    final versionMethod = link[LedMethod.version];
    if (versionMethod != null) {
      final answer = firmwareTry(hw, versionMethod, [1, 0, 0, 0]);
      if (answer != null && answer.length >= 3 && answer[0] == 0) {
        version = answer[1] | (answer[2] << 8);
      }
    }
    return LedState(
      link: link,
      zones: zones,
      version: version,
      coding: coding,
    );
  } on HwException catch (error) {
    return LedState(link: link, problem: error.toString());
  }
}

String _byte(int raw) => '0x${raw.toRadixString(16).padLeft(2, '0')}';

/// Switches what a light shows, then asks the light what it shows.
///
/// The request is (methods, light, indicator, coding). The light's answer
/// after the switch is read by the coding it proves, so a firmware that
/// answers the other way from what Ember took on trust is understood here,
/// and the returned light carries that coding.
LedZone setIndicator(RawHw hw, (LedLink, int, int, IndicatorCoding) request) {
  final (link, type, indicator, assumed) = request;
  final before = _showing(hw, link, type);
  firmwareData(hw, _need(link, LedMethod.setIndicator), [type, indicator]);
  final after = _showing(hw, link, type);
  final coding = codingAfterChange(before, after, indicator, assumed);
  final zone = readZone(hw, link, type, coding, showing: after);
  if (zone.indicator != indicator) {
    final asked = Indicator.name(indicator);
    throw HwException(
      zone.indicator == null
          ? 'The firmware said yes to $asked, but ${zone.name} then gave '
                'an answer Ember cannot read: ${_byte(after)}'
          : 'The firmware said yes to $asked, but ${zone.name} still '
                'reports ${Indicator.name(zone.indicator!)}. Its answer was '
                '${_byte(after)}',
    );
  }
  return zone;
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

/// Changes settings of a light's current indicator, then reads them back.
/// The request is (methods, light, indicator, changes, coding). Values
/// outside the specification's range are refused before they are sent.
LedZone setItems(
  RawHw hw,
  (LedLink, int, int, Map<int, int>, IndicatorCoding) request,
) {
  final (link, type, indicator, changes, coding) = request;
  final before = readZone(hw, link, type, coding);
  if (before.indicator != indicator) {
    throw HwException('${before.name} changed while you were editing it');
  }
  final set = _need(link, LedMethod.setItem);
  for (final entry in changes.entries) {
    final spec = before.items.where((i) => i.index == entry.key).firstOrNull;
    if (spec == null) {
      throw HwException('${before.name} does not have that setting');
    }
    final (low, high) = itemRange(spec.kind);
    if (entry.value < low || entry.value > high) {
      throw HwException('That value is outside what ${before.name} takes');
    }
    firmwareData(hw, set, [type, indicator, entry.key, entry.value]);
  }
  final after = readZone(hw, link, type, coding);
  for (final entry in changes.entries) {
    final got = after.values[entry.key];
    if (got != entry.value) {
      final spec = before.items.firstWhere((i) => i.index == entry.key);
      throw HwException(
        'The firmware said yes, but ${after.name} reads back '
        '${_itemName(spec.kind)} ${got ?? 'nothing'} where Ember sent '
        '${entry.value}',
      );
    }
  }
  return after;
}

/// Turns every light that can be turned off, off, then reads the lights
/// and says which, if any, stayed on. The request is (methods, coding).
LedState allOff(RawHw hw, (LedLink, IndicatorCoding?) request) {
  final (link, known) = request;
  final state = readLeds(hw, known);
  if (state.problem != null) throw HwException(state.problem!);
  final asked = <int>{};
  for (final zone in state.zones) {
    if (zone.indicators & (1 << Indicator.off) != 0 &&
        zone.indicator != Indicator.off) {
      firmwareData(hw, _need(link, LedMethod.setIndicator), [
        zone.type,
        Indicator.off,
      ]);
      asked.add(zone.type);
    }
  }
  // Off answers 6 as a number and 64 as a bit, so these answers settle the
  // coding whatever the lights showed before.
  final after = readLeds(hw, state.coding);
  if (after.problem != null) throw HwException(after.problem!);
  final still = [
    for (final zone in after.zones)
      if (asked.contains(zone.type) && zone.indicator != Indicator.off)
        zone.name,
  ];
  if (still.isNotEmpty) {
    throw HwException(
      'The firmware said yes, but ${still.join(', ')} '
      '${still.length == 1 ? 'does' : 'do'} not report Off',
    );
  }
  return after;
}

/// Asks the firmware to keep the lights as they are now across restarts.
void saveLeds(RawHw hw, LedLink link) {
  firmwareData(hw, _need(link, LedMethod.save), [1]);
}
