import 'cooling.dart';
import 'leds.dart';
import 'raw.dart';

/// Everything Ember can read about this computer, as text to copy and send.
/// It only reads. It holds no names, serial numbers or addresses: the model,
/// firmware version and the firmware's own answers. The hub puts the changes
/// that were tried under it, kept to the same promise (`withoutNames`).
String buildReport(RawHw hw, String appVersion) {
  final out = StringBuffer();
  void line([String text = '']) => out.writeln(text);
  void section(String title) {
    line();
    line('== $title ==');
  }

  String guard(String Function() read) {
    try {
      return read();
    } on HwException catch (error) {
      return 'failed: $error';
    }
  }

  line('Ember $appVersion hardware report');
  line('Administrator: ${hw.elevated ? 'yes' : 'no'}');

  section('Computer');
  try {
    for (final entry in hw.systemInfo().entries) {
      line('${entry.key}: ${entry.value}');
    }
  } on HwException catch (error) {
    line('failed: $error');
  }

  section('Firmware methods');
  var methods = const <WmiMethod>[];
  try {
    methods = hw.wmiMethods();
    for (final m in methods) {
      line(
        '${m.id.toString().padLeft(5)}  ${m.name}'
        '  in(${m.inputs.join(', ')})  out(${m.outputs.join(', ')})',
      );
    }
    if (methods.isEmpty) line('none');
  } on HwException catch (error) {
    line('failed: $error');
  }

  section('Capabilities');
  final cooling = readCooling(hw, null);
  line('report: ${hex(cooling.capability)}');
  line('fan controller: ${ecName(cooling.ec)}');
  for (final feature in cooling.features) {
    if (feature.supported) {
      line(
        '${feature.name}: yes (interfaces 0x'
        '${feature.interfaces.toRadixString(16)}, order ${feature.priority})',
      );
    }
  }

  section('Fans');
  line('capability: ${hex(cooling.fanCapability)}');
  line(
    'fans: ${cooling.fanCount}, modes: '
    '${cooling.modes.map(fanModeName).join(', ')}, BIOS mode: '
    '${cooling.biosMode == null ? 'unknown' : fanModeName(cooling.biosMode!)}'
    '${cooling.perFanLayout ? ', per-fan layout' : ''}',
  );
  for (final entry in cooling.presets.entries) {
    line('preset ${fanModeName(entry.key)}: ${hex(entry.value)}');
  }
  line('driver: ${cooling.driverPresent ? 'present' : 'not found'}');
  line(
    'controller table: '
    '${cooling.table == null ? 'not read' : hex(cooling.table!)}',
  );
  final records = fanRecords(cooling.ec, cooling.table, cooling.fanCount);
  for (final (fan, record) in records.indexed) {
    line(
      'fan ${fan + 1}: curve ${hex(record.curve)}, '
      '${record.held ? 'held at ${record.percent}%' : 'following its curve'}',
    );
  }
  line(
    'running: ${cooling.activeMode == null ? 'no preset matches' : fanModeName(cooling.activeMode!)}'
    '${cooling.fanLevel != null
        ? ', every fan held at ${cooling.fanLevel}%'
        : cooling.fixedSpeed
        ? ', a fan is held at a fixed level'
        : ''}',
  );
  if (cooling.driverPresent) {
    for (final section in const [1, 2]) {
      line(
        'speeds, section $section: '
        '${guard(() => hex(hw.driverIo(Ioctl.readFanSpeed, [section])))}',
      );
    }
    line(
      'temperatures: '
      '${guard(() => hex(hw.driverIo(Ioctl.readTemperatures)))}',
    );
  }

  section('Power');
  for (final p in cooling.profiles) {
    line(
      '${p.name}: PL1 ${p.pl1} W, PL2 ${p.pl2} W, tau ${p.tau} s'
      '${p.biosDefault ? ' (BIOS choice)' : ''}',
    );
  }
  final limit = cooling.limit;
  line(
    limit == null
        ? 'limit: not read'
        : 'limit: 0x${limit.raw.toRadixString(16)} = PL1 ${limit.pl1} W, '
              'PL2 ${limit.pl2} W, tau code ${limit.tauCode}'
              '${limit.locked ? ', locked' : ''}',
  );
  for (final entry in cooling.problems.entries) {
    line('problem (${entry.key}): ${entry.value}');
  }

  section('Lights');
  final leds = readLeds(hw, null);
  line(
    'methods: '
    '${leds.link.entries.map((e) => '${e.key}=${e.value}').join(', ')}',
  );
  if (leds.version != null) {
    line('specification: 0x${leds.version!.toRadixString(16)}');
  }
  if (leds.problem != null) line('problem: ${leds.problem}');
  if (leds.zones.isNotEmpty) {
    final how = leds.coding == IndicatorCoding.number ? 'numbers' : 'bits';
    final why = leds.codingProven
        ? 'the answers below settle it'
        : 'taken on trust, nothing below settles it';
    line('showing answers read as: $how ($why)');
  }
  final query = leds.link[LedMethod.query];
  if (query != null) {
    line('types: ${guard(() => hex(hw.wmiCall(query, [0, 0, 0, 0])))}');
  }
  // A question the firmware would not answer is asked again for its own
  // words.
  String refusal(List<int> question) =>
      '(${guard(() => hex(hw.wmiCall(leds.link[LedMethod.get]!, question)))})';
  for (final zone in leds.zones) {
    final raw = zone.rawIndicator, shows = zone.indicator;
    line(
      '${zone.type} ${zone.name}: ${zone.color.name}, choices 0x'
      '${zone.indicators.toRadixString(16)}, showing raw '
      '${raw == null ? refusal([0, zone.type, 0, 0]) : '0x${raw.toRadixString(16)}'}'
      ' = ${shows == null ? 'unreadable' : Indicator.name(shows)}',
    );
    if (shows == null || zone.items.isEmpty) continue;
    final settings = [
      for (final ItemSpec(:index) in zone.items)
        '$index=${zone.values[index] ?? refusal([1, zone.type, shows, index])}',
    ];
    line('    ${settings.join(' ')}');
  }

  section('Windows sensors');
  line(guard(() => '${hw.sample()}'));
  return out.toString();
}
