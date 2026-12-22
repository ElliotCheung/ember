import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'raw.dart';
import 'worker.dart';

typedef _AbiC = Int32 Function();
typedef _AbiD = int Function();
typedef _TextC = Int32 Function(Pointer<Char>, Int32);
typedef _TextD = int Function(Pointer<Char>, int);
typedef _TextDetailC = Int32 Function(Pointer<Char>, Int32, Pointer<Uint32>);
typedef _TextDetailD = int Function(Pointer<Char>, int, Pointer<Uint32>);
typedef _RelaunchC = Int32 Function(Pointer<Utf8>, Pointer<Uint32>);
typedef _RelaunchD = int Function(Pointer<Utf8>, Pointer<Uint32>);
typedef _WmiCallC =
    Int32 Function(
      Pointer<Utf8>,
      Pointer<Uint8>,
      Int32,
      Pointer<Uint8>,
      Int32,
      Pointer<Int32>,
      Pointer<Uint32>,
    );
typedef _WmiCallD =
    int Function(
      Pointer<Utf8>,
      Pointer<Uint8>,
      int,
      Pointer<Uint8>,
      int,
      Pointer<Int32>,
      Pointer<Uint32>,
    );
typedef _DriverIoC =
    Int32 Function(
      Uint32,
      Pointer<Uint8>,
      Int32,
      Pointer<Uint8>,
      Int32,
      Pointer<Int32>,
      Pointer<Uint32>,
    );
typedef _DriverIoD =
    int Function(
      int,
      Pointer<Uint8>,
      int,
      Pointer<Uint8>,
      int,
      Pointer<Int32>,
      Pointer<Uint32>,
    );

/// What each stage code from the DLL means, in plain words.
String stageMessage(int code) => _stage(code);

String _stage(int code) => switch (code) {
  -1 => 'The request was not one Ember knows how to make',
  -2 => 'Windows would not start its management service for this call',
  -3 => 'Windows would not open its hardware management interface',
  -4 => 'This computer has no Intel NUC firmware interface',
  -5 => 'The firmware does not have this function',
  -6 => 'The firmware function takes a kind of input Ember does not know',
  -7 => 'The firmware interface is present but not answering',
  -8 => 'The firmware refused the call',
  -9 => 'The firmware answered in a form Ember does not know',
  -10 => 'The answer was larger than expected',
  -11 => 'The Intel NUC Performance Driver is not installed or not running',
  -12 => 'Windows would not open the Intel NUC Performance Driver',
  -13 => 'This is not a request Ember sends to the driver',
  -14 => 'The Intel NUC Performance Driver refused the request',
  -16 => 'Windows would not open the screen\'s port',
  -17 => 'The screen stopped answering',
  -18 => 'Windows would not open the screen over USB',
  _ => 'The call failed',
};

/// The real computer, through `ember_hw.dll` beside the app.
class NativeHw implements RawHw {
  static const _abi = 3;
  static DynamicLibrary? _library;

  /// Set by the tests to try a built helper. The app never sets it: it
  /// only ever loads the helper from its own folder, and no environment
  /// variable or setting can point it elsewhere.
  static String? libraryPath;

  static DynamicLibrary _open() {
    final existing = _library;
    if (existing != null) return existing;
    final folder = File(Platform.resolvedExecutable).parent.path;
    final library = DynamicLibrary.open(libraryPath ?? '$folder\\ember_hw.dll');
    final abi = library.lookupFunction<_AbiC, _AbiD>('ember_abi')();
    if (abi != _abi) {
      throw HwException(
        'ember_hw.dll is from another version of Ember. Replace the whole '
        'folder with one build',
      );
    }
    return _library = library;
  }

  /// The helper itself, for the few callers that are not about the NUC's
  /// own hardware (the USB screen).
  static DynamicLibrary get library => _open();

  final DynamicLibrary _dll = _open();

  String _text(String symbol, {int capacity = 1 << 16}) => using((arena) {
    final buffer = arena<Uint8>(capacity).cast<Char>();
    final result = _dll.lookupFunction<_TextC, _TextD>(symbol)(
      buffer,
      capacity,
    );
    if (result != 0) throw HwException(_stage(result));
    return buffer.cast<Utf8>().toDartString();
  });

  @override
  bool get elevated =>
      _dll.lookupFunction<_AbiC, _AbiD>('ember_is_elevated')() == 1;

  @override
  Map<String, String> systemInfo() => {
    for (final entry
        in (jsonDecode(_text('ember_system_info')) as Map<String, dynamic>)
            .entries)
      entry.key: '${entry.value}'.trim(),
  };

  @override
  List<WmiMethod> wmiMethods() => using((arena) {
    const capacity = 1 << 17;
    final buffer = arena<Uint8>(capacity).cast<Char>();
    final detail = arena<Uint32>();
    final result = _dll.lookupFunction<_TextDetailC, _TextDetailD>(
      'ember_wmi_methods',
    )(buffer, capacity, detail);
    if (result != 0) throw HwException(_stage(result), detail.value);
    final list = jsonDecode(buffer.cast<Utf8>().toDartString()) as List;
    String describe(dynamic p) => '${p['name']}:${p['type']}';
    return [
      for (final m in list.cast<Map<String, dynamic>>())
        WmiMethod(
          m['name'] as String,
          m['id'] as int,
          inputs: [for (final p in m['in'] as List) describe(p)],
          outputs: [for (final p in m['out'] as List) describe(p)],
        ),
    ];
  });

  @override
  Uint8List wmiCall(String method, List<int> input) => using((arena) {
    const capacity = 4096;
    final name = method.toNativeUtf8(allocator: arena);
    final inBytes = arena<Uint8>(input.isEmpty ? 1 : input.length);
    inBytes.asTypedList(input.length).setAll(0, input);
    final out = arena<Uint8>(capacity);
    final length = arena<Int32>();
    final detail = arena<Uint32>();
    final result = _dll.lookupFunction<_WmiCallC, _WmiCallD>('ember_wmi_call')(
      name,
      inBytes,
      input.length,
      out,
      capacity,
      length,
      detail,
    );
    if (result != 0) throw HwException(_stage(result), detail.value);
    return Uint8List.fromList(out.asTypedList(length.value));
  });

  @override
  bool get driverPresent =>
      _dll.lookupFunction<_AbiC, _AbiD>('ember_driver_present')() == 1;

  @override
  Uint8List driverIo(int code, [List<int> input = const []]) => using((arena) {
    const capacity = 256;
    final inBytes = arena<Uint8>(input.isEmpty ? 1 : input.length);
    inBytes.asTypedList(input.length).setAll(0, input);
    final out = arena<Uint8>(capacity);
    final length = arena<Int32>();
    final detail = arena<Uint32>();
    final result = _dll.lookupFunction<_DriverIoC, _DriverIoD>(
      'ember_driver_io',
    )(code, inBytes, input.length, out, capacity, length, detail);
    if (result != 0) {
      if (result == -12 && detail.value == 5) {
        throw const HwException(
          'Windows only lets an administrator use the Intel NUC Performance '
          'Driver',
          5,
        );
      }
      throw HwException(_stage(result), detail.value);
    }
    return Uint8List.fromList(out.asTypedList(length.value));
  });

  @override
  Map<String, dynamic> sample() =>
      jsonDecode(_text('ember_sample')) as Map<String, dynamic>;

  @override
  Map<String, dynamic> session() =>
      jsonDecode(_text('ember_session', capacity: 2048))
          as Map<String, dynamic>;

  /// Asks Windows to start the app again as administrator.
  bool relaunch(List<String> arguments) => using((arena) {
    final detail = arena<Uint32>();
    final text = arguments.join(' ').toNativeUtf8(allocator: arena);
    return _dll.lookupFunction<_RelaunchC, _RelaunchD>(
          'ember_relaunch_elevated',
        )(text, detail) ==
        0;
  });
}

/// The real computer. Every task runs on one worker isolate that opens the
/// helper once, so a slow firmware call never freezes the window, and a
/// call that hangs is given up after its time (see [HwWorker]).
class NativeBackend implements Backend {
  final _worker = HwWorker(_open);

  static RawHw _open() => NativeHw();

  /// How many worker isolates this run has started: more than one means a
  /// call was given up.
  int get workersStarted => _worker.started;

  @override
  bool get demo => false;

  @override
  Future<T> run<A, T>(
    T Function(RawHw hw, A argument) task,
    A argument, {
    Duration? timeout,
  }) => _worker.run(task, argument, timeout: timeout);

  @override
  bool relaunchElevated(List<String> arguments) {
    try {
      return NativeHw().relaunch(arguments);
    } on Object {
      return false;
    }
  }
}
