import 'dart:math' as math;
import 'dart:typed_data';

import 'cooling.dart';
import 'leds.dart';
import 'raw.dart';

/// Whose lights the pretend NUC has.
enum SimLights {
  /// The NUC 11 Enthusiast's: every question and setting is answered as its
  /// firmware's own code does it, slips included. docs/hardware.md has what
  /// was read there, and test/firmware_test.dart compares the two.
  nuc11,

  /// Everything the specification describes, each setting on its own, for
  /// what that NUC leaves out.
  specification,
}

/// A pretend NUC, for the demo mode and the tests. It answers the firmware
/// calls and driver requests the way a real one's firmware, the published
/// interface and Intel's own service do, and remembers what it is told, so
/// every screen can be tried with nothing at stake.
///
/// The method names for the lights are made up: real firmware has its own,
/// which is why Ember finds them by number.
class SimHw implements RawHw {
  final EcKind ec;
  final bool hasFirmware;
  final SimLights lights;

  /// How it answers "what does this light show": with the indicator's
  /// number, as the specification says, or with its bit, as some firmware
  /// might.
  final IndicatorCoding indicatorCoding;

  /// A firmware that says yes to every light change and changes nothing.
  final bool deafLights;

  @override
  bool elevated;

  @override
  bool driverPresent;

  bool powerLocked;

  /// The graphics card's temperature, to try what Ember does when the NUC
  /// runs hot; null for the usual gentle wave.
  int? gpuCelsius;

  /// Every write that reached the pretend hardware, for the tests.
  final List<String> log = [];

  SimHw({
    this.ec = EcKind.nuc21,
    this.hasFirmware = true,
    this.lights = SimLights.nuc11,
    this.indicatorCoding = IndicatorCoding.number,
    this.deafLights = false,
    Map<int, int>? showing,
    this.elevated = true,
    this.driverPresent = true,
    this.powerLocked = false,
  }) {
    _table = _tableFor(_preset(1));
    if (showing != null) _indicator.addAll(showing);
    for (final type in _zones) {
      for (final MapEntry(key: indicator, value: listed) in _listed.entries) {
        for (final item in itemsFor(indicator, ColorKind.rgb)) {
          final value = _start(type, indicator, item);
          if (listed & (1 << item.index) == 0 || value == null) continue;
          _values[_place(type, indicator, item)] = value;
        }
      }
    }
  }

  static const _zones = [0, 2, 4, 5, 6];

  /// The settings listed for each thing a light can show, one bit each.
  late final Map<int, int> _listed = switch (lights) {
    SimLights.nuc11 => const {
      Indicator.powerState: 0x03f03f,
      Indicator.drive: 0x1f,
      Indicator.network: 0x1e,
      Indicator.software: 0x3f,
      Indicator.powerLimit: 0x1f,
    },
    SimLights.specification => {
      for (var indicator = 0; indicator < Indicator.off; indicator++)
        indicator: itemsFor(
          indicator,
          ColorKind.rgb,
        ).fold(0, (mask, item) => mask | 1 << item.index),
    },
  };

  final Map<int, int> _indicator = {0: 0, 2: 0, 4: 1, 5: 2, 6: 5};

  /// The light settings, by where they are kept.
  final Map<Object, int> _values = {};
  bool saved = false;

  late Uint8List _table;
  int _limit = (65 << 3) | (1 << 15) | (15 << 17) | ((109 << 3) << 32);
  int _tick = 0;

  static const _profiles = [
    ('MAX PERFORMANCE', 65, 109, 28),
    ('BALANCED', 45, 64, 28),
    ('LOW POWER', 28, 40, 8),
  ];

  /// What a setting starts with. Nobody has had a light always on yet: it
  /// has no style there, and its speed is nothing.
  int? _start(int type, int indicator, ItemSpec item) => switch (item.kind) {
    ItemKind.brightness => 80,
    ItemKind.behavior =>
      indicator == Indicator.software
          ? null
          : type == 2
          ? 1
          : 0,
    ItemKind.frequency => indicator == Indicator.software ? 0 : 4,
    ItemKind.red => const {0: 0x2c, 2: 0xc9, 4: 0xff, 5: 0x20, 6: 0xf0}[type]!,
    ItemKind.green => const {
      0: 0x7b,
      2: 0x6a,
      4: 0xff,
      5: 0xc0,
      6: 0xa0,
    }[type]!,
    ItemKind.blue => const {0: 0xe5, 2: 0x4b, 4: 0xff, 5: 0x60, 6: 0x10}[type]!,
    _ => 0,
  };

  /// Where a setting is kept. The NUC 11 has one colour for a light,
  /// whatever it shows, and another for standby.
  Object _place(int type, int indicator, ItemSpec item) =>
      switch ((lights, item.kind)) {
        (SimLights.nuc11, ItemKind.red || ItemKind.green || ItemKind.blue) => (
          type,
          item.index >= 12,
          item.kind,
        ),
        _ => (type, indicator, item.index),
      };

  @override
  Map<String, String> systemInfo() => {
    'manufacturer': 'Intel(R) Client Systems',
    'product': 'NUC11PHi7',
    'board': 'NUC11PHBi7',
    'bios': switch (lights) {
      SimLights.nuc11 => 'PHTGL579.0077.2023.0428.1640',
      SimLights.specification => 'PRETEND1.0001.2023.0428.1640',
    },
    'biosDate': '04/28/2023',
    'processor': '11th Gen Intel(R) Core(TM) i7-1165G7 @ 2.80GHz',
    'windows': 'Windows Server 2025 Standard',
    'build': '26100',
  };

  @override
  List<WmiMethod> wmiMethods() {
    if (!hasFirmware) {
      throw const HwException(
        'This computer has no Intel NUC firmware interface',
        0x80041010,
      );
    }
    const io = (['Cmd:19'], ['Data:13']);
    return [
      for (final (name, id) in const [
        ('QueryLed', 3),
        ('GetLed', 4),
        ('SetLedIndicator', 5),
        ('SetLedControlItem', 6),
        ('SaveLedConfig', 7),
        ('SwitchLedType', 8),
        ('LedSpecVersion', 9),
        (Wmi.capability, 0x601),
        (Wmi.profileReport, 0x602),
        (Wmi.accessV1, 0x603),
      ])
        WmiMethod(name, id, inputs: io.$1, outputs: io.$2),
    ];
  }

  Uint8List _answer(int status, [List<int> data = const []]) =>
      Uint8List.fromList([status, ...data, 0, 0, 0].sublist(0, 4));

  /// The setting an answer or a change is about, or null when the code has
  /// none by that number: the brightness of a light that is always on is
  /// listed by the NUC 11, and then forgotten.
  ItemSpec? _item(int indicator, int index) {
    if (lights == SimLights.nuc11 &&
        indicator == Indicator.software &&
        index == 0) {
      return null;
    }
    return itemsFor(indicator, ColorKind.rgb)
        .where((item) => item.index == index)
        .where((item) => _listed[indicator]! & (1 << item.index) != 0)
        .firstOrNull;
  }

  /// The answer to a setting of a light or of something to show that this
  /// firmware does not have; null when it has both.
  int? _refusal(int type, int indicator) => !_zones.contains(type)
      ? (type == 1 || type == 3 ? 0xE1 : 0xE2)
      : _listed.containsKey(indicator)
      ? null
      : 0xE2;

  /// The highest number that means something. The choices are kept as one
  /// bit each; any other number leaves a choice as good as never made.
  int _highest(ItemKind kind) => switch (kind) {
    ItemKind.behavior || ItemKind.driveBehavior => 3,
    ItemKind.limitScheme => 1,
    _ => 255,
  };

  @override
  Uint8List wmiCall(String method, List<int> input) {
    if (!hasFirmware) {
      throw const HwException(
        'This computer has no Intel NUC firmware interface',
        0x80041010,
      );
    }
    final c = [...input, 0, 0, 0, 0];
    switch (method) {
      case 'QueryLed':
        final known = _zones.contains(c[1]);
        switch (c[0]) {
          case 0:
            return _answer(0, [
              _zones.fold(0, (types, type) => types | 1 << type),
            ]);
          case 1:
            return known ? _answer(0, [4]) : _answer(0xE2);
          case 2:
            return known
                ? _answer(0, [
                    _listed.keys.fold(1 << Indicator.off, (m, i) => m | 1 << i),
                  ])
                : _answer(0xE2);
          case 3:
            final mask = known ? _listed[c[2]] : null;
            return mask == null
                ? _answer(0xE2)
                : _answer(0, [mask & 0xff, (mask >> 8) & 0xff, mask >> 16]);
        }
        return _answer(0xE4);
      case 'GetLed':
        if (c[0] == 0) {
          if (!_zones.contains(c[1])) return _answer(0xE2);
          final now = _indicator[c[1]]!;
          if (now != Indicator.off && !_listed.containsKey(now)) {
            return _answer(0xE4);
          }
          return _answer(0, [
            indicatorCoding == IndicatorCoding.number ? now : 1 << now,
          ]);
        }
        if (c[0] == 1) {
          final refusal = _refusal(c[1], c[2]);
          if (refusal != null) return _answer(refusal);
          final item = _item(c[2], c[3]);
          final value = item == null ? null : _values[_place(c[1], c[2], item)];
          return value == null ? _answer(0xE4) : _answer(0, [value]);
        }
        return _answer(0xE4);
      case 'SetLedIndicator':
        if (!_zones.contains(c[0])) {
          return _answer(c[0] == 1 || c[0] == 3 ? 0xE1 : 0xE4);
        }
        if (c[1] != Indicator.off && !_listed.containsKey(c[1])) {
          return _answer(0xE2);
        }
        if (!deafLights) _indicator[c[0]] = c[1];
        log.add('led ${c[0]} indicator ${c[1]}');
        return _answer(0);
      case 'SetLedControlItem':
        final refusal = _refusal(c[0], c[1]);
        if (refusal != null) return _answer(refusal);
        final item = _item(c[1], c[2]);
        if (item == null) return _answer(0xE4);
        // Another slip: front light 3's blue, while it is always on, is
        // kept as front light 1's.
        final slip =
            lights == SimLights.nuc11 &&
            c[0] == 6 &&
            c[1] == Indicator.software &&
            item.kind == ItemKind.blue;
        final place = _place(slip ? 4 : c[0], c[1], item);
        if (deafLights) {
          // It says yes, and that is all.
        } else if (c[3] > _highest(item.kind)) {
          _values.remove(place);
        } else {
          _values[place] = c[3];
        }
        log.add('led ${c[0]} indicator ${c[1]} item ${c[2]} = ${c[3]}');
        return _answer(0);
      case 'SaveLedConfig':
        if (c[0] != 1) return _answer(0xE1);
        saved = true;
        log.add('led save');
        return _answer(0);
      case 'SwitchLedType':
        return _answer(0xE1);
      case 'LedSpecVersion':
        return _answer(0, [0x26, 0x01]);
      case Wmi.capability:
        final bytes = Uint8List(54);
        bytes[1] = switch (ec) {
          EcKind.nuc22 => 1,
          EcKind.nuc23 => 3,
          _ => 0,
        };
        for (final feature in const [0, 5, 7, 8]) {
          bytes[3 + 3 * feature] = 0x80;
          bytes[4 + 3 * feature] = 1;
        }
        return bytes;
      case Wmi.accessV1 || Wmi.profileReport:
        if (c[0] == 2 && c[1] == 1) {
          return Uint8List.fromList([0, 1, 0, 2, 7, 1]);
        }
        if (c[0] == 2 && c[1] == 2) {
          return c[2] < 3 ? _preset(c[2]) : _answer(0xE4);
        }
        if (c[0] == 1) {
          final bytes = Uint8List(4 + 35 * _profiles.length);
          bytes[3] = _profiles.length;
          for (var i = 0; i < _profiles.length; i++) {
            final at = 4 + 35 * i;
            final (name, pl1, pl2, tau) = _profiles[i];
            // The BIOS's own choice is marked with 0x80 before its name.
            final marked = i == 1;
            if (marked) bytes[at] = 0x80;
            bytes.setAll(at + (marked ? 1 : 0), name.codeUnits);
            bytes[at + 32] = pl1;
            bytes[at + 33] = pl2;
            bytes[at + 34] = tau;
          }
          return bytes;
        }
        return _answer(0xE1);
    }
    throw const HwException('The firmware does not have this function');
  }

  /// The firmware's table for a mode: two fans, fourteen bytes each.
  Uint8List _preset(int mode) {
    final bytes = Uint8List(90);
    bytes[1] = 1;
    const minDuty = [20, 30, 45], minTemp = [60, 50, 40];
    for (var fan = 0; fan < 2; fan++) {
      bytes.setAll(3 + 14 * fan, [
        fan + 1, 95, minTemp[mode], minDuty[mode], 2 + mode, 35, //
        0, 90, minTemp[mode] + 5, minDuty[mode], 2, 35, 0, 0,
      ]);
    }
    return bytes;
  }

  /// Stores a table the way Intel's driver does, byte for byte.
  Uint8List _tableFor(Uint8List input) {
    final table = Uint8List(100);
    var at = 0;
    for (var i = 3; i < 90; i++) {
      if (ec == EcKind.nuc21) {
        if (i % 14 == 1 && i > 14) {
          table[at] = input[i] >> 7;
          table[at + 1] = input[i] & 0x7f;
          at += 2;
        } else if (i == 16) {
          at += 3;
        } else {
          table[at++] = input[i];
        }
      } else {
        table[at++] = input[i];
        if (i % 14 == 2 && i > 14) at += 2;
      }
    }
    return Uint8List.sublistView(table, 0, 94);
  }

  /// The level each fan is held at, or null while it follows its curve.
  List<int?> get _held {
    final records = fanRecords(ec, _table, 2);
    return [
      for (var fan = 0; fan < 2; fan++)
        fan < records.length && records[fan].held ? records[fan].percent : null,
    ];
  }

  int get _mode {
    for (var mode = 0; mode < 3; mode++) {
      if (tableMatches(ec, _table, _preset(mode), 2)) return mode;
    }
    return 1;
  }

  double _wave(double period, [double phase = 0]) =>
      0.5 + 0.5 * math.sin(_tick / period + phase);

  @override
  Uint8List driverIo(int code, [List<int> input = const []]) {
    if (!driverPresent) {
      throw const HwException(
        'The Intel NUC Performance Driver is not installed or not running',
      );
    }
    if (!elevated) {
      throw const HwException(
        'Windows only lets an administrator use the Intel NUC Performance '
        'Driver',
        5,
      );
    }
    switch (code) {
      case Ioctl.readPowerLimit:
        final data = ByteData(8)
          ..setUint64(0, _limit | (powerLocked ? 1 << 63 : 0), Endian.little);
        return data.buffer.asUint8List();
      case Ioctl.writePowerLimit:
        if (input.length != 8) break;
        _limit = ByteData.sublistView(
          Uint8List.fromList(input),
        ).getUint64(0, Endian.little);
        log.add('power limit 0x${_limit.toRadixString(16)}');
        return Uint8List(0);
      case Ioctl.writeFanTable21 || Ioctl.writeFanTable22:
        final right = ec == EcKind.nuc21
            ? Ioctl.writeFanTable21
            : Ioctl.writeFanTable22;
        if (input.length != 90 || code != right) break;
        _table = _tableFor(Uint8List.fromList(input));
        log.add('fan table ${hex(input.sublist(0, 17))}');
        return Uint8List(0);
      case Ioctl.readFanTable:
        return Uint8List.fromList(_table);
      case Ioctl.readFanSpeed:
        final base = const [1100, 1700, 2600][_mode];
        final held = _held;
        final cpu = held[0] != null
            ? 48 * held[0]! + (30 * _wave(7)).round()
            : base + (300 * _wave(7)).round();
        final gpu = held[1] != null
            ? 46 * held[1]! + (30 * _wave(11, 1)).round()
            : base - 200 + (250 * _wave(11, 1)).round();
        final data = Uint8List(18);
        data.setAll(0, [1, cpu >> 8, cpu & 0xff, 2, gpu >> 8, gpu & 0xff]);
        return data;
      case Ioctl.readTemperatures:
        final data = Uint8List(15);
        data.setAll(0, [
          gpuCelsius ?? 48 + (6 * _wave(9)).round(),
          58 + (10 * _wave(5)).round() - 4 * _mode,
          55 + (6 * _wave(6)).round(),
        ]);
        return data;
    }
    throw const HwException('This is not a request Ember sends to the driver');
  }

  @override
  Map<String, dynamic> sample() {
    _tick++;
    const gib = 1024 * 1024 * 1024;
    return {
      'cpuLoad': 12 + 30 * _wave(5) + 8 * _wave(1.3),
      'memoryTotal': 32 * gib,
      'memoryFree': ((18 - 3 * _wave(13)) * gib).round(),
      'uptimeSeconds': 3 * 86400 + 4 * 3600 + _tick,
      'drives': [
        {'name': 'C:', 'total': 1000 * gib, 'free': 612 * gib},
        {'name': 'D:', 'total': 4000 * gib, 'free': 1480 * gib},
      ],
      'zones': [
        {'name': r'\_TZ.TZ00', 'celsius': 41.0 + 4 * _wave(8)},
      ],
      'gpus': [
        {
          'name': 'NVIDIA GeForce RTX 2060',
          'celsius': gpuCelsius ?? 48 + (6 * _wave(9)).round(),
          'load': (22 * _wave(4)).round(),
          'memoryTotal': 6 * gib,
          'memoryUsed': (1.1 * gib).round(),
          'fanPercent': 30 + (10 * _wave(9)).round(),
          'watts': 14.0 + 20 * _wave(4),
        },
      ],
    };
  }

  @override
  Map<String, dynamic> session() => {
    'state': 0,
    'protocol': 2,
    'client': 'STUDY-LAPTOP',
  };
}

/// Runs tasks against one [SimHw], inline.
class SimBackend implements Backend {
  final SimHw hw;
  SimBackend([SimHw? hw]) : hw = hw ?? SimHw();

  @override
  bool get demo => true;

  /// For the tests: a call to a task this answers a future for waits for
  /// that future before it runs, as a call does that hangs in the firmware.
  /// With a future that never completes, the call never answers.
  Future<void>? Function(Function task)? stall;

  /// For the tests: a task that should fail, and what it fails with.
  Object? Function(Function task)? fault;

  @override
  Future<T> run<A, T>(
    T Function(RawHw hw, A argument) task,
    A argument, {
    Duration? timeout,
  }) {
    Future<T> answer() async {
      final wait = stall?.call(task);
      if (wait != null) await wait;
      final error = fault?.call(task);
      if (error != null) throw error;
      return task(hw, argument);
    }

    final answered = answer();
    return timeout == null
        ? answered
        : answered.timeout(timeout, onTimeout: () => throw HwTimeout(timeout));
  }

  @override
  bool relaunchElevated(List<String> arguments) {
    hw.elevated = true;
    return false;
  }
}
