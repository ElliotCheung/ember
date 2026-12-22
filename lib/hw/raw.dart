import 'dart:typed_data';

/// One method of the firmware's WMI object, as Windows describes it.
class WmiMethod {
  final String name;

  /// The firmware's own number for the method; -1 when it has none.
  final int id;
  final List<String> inputs, outputs;
  const WmiMethod(
    this.name,
    this.id, {
    this.inputs = const [],
    this.outputs = const [],
  });
}

/// A call to the hardware that did not go through.
class HwException implements Exception {
  /// Where it stopped, in words a person can act on.
  final String message;

  /// The Windows error or HRESULT behind it, 0 when there is none.
  final int detail;
  const HwException(this.message, [this.detail = 0]);

  String get code =>
      detail == 0 ? '' : '0x${detail.toRadixString(16).padLeft(8, '0')}';

  @override
  String toString() => code.isEmpty ? message : '$message ($code)';
}

/// A call that got no answer in its time. The call itself may still be
/// stuck in the firmware or the driver; Ember has stopped waiting for it.
class HwTimeout extends HwException {
  final Duration after;
  HwTimeout(this.after)
    : super(
        'This computer did not answer within '
        '${after.inSeconds < 1 ? 1 : after.inSeconds} seconds',
      );
}

/// The few things Ember asks of the computer, one blocking call each.
///
/// Two implementations: [NativeHw] talks to the real firmware and driver
/// through the app's DLL, and `SimHw` is a pretend NUC for the demo mode and
/// the tests. Everything above this line is the same for both.
abstract class RawHw {
  /// Whether the app runs as administrator.
  bool get elevated;

  /// Maker, model, firmware version and so on.
  Map<String, String> systemInfo();

  /// The methods of the firmware's WMI object. Throws when there is none.
  List<WmiMethod> wmiMethods();

  /// Runs one firmware method with its four command bytes.
  Uint8List wmiCall(String method, List<int> input);

  /// Whether Intel's NUC Performance Driver is installed and running.
  bool get driverPresent;

  /// Sends one request to that driver.
  Uint8List driverIo(int code, [List<int> input = const []]);

  /// Load, memory, drives and graphics card, from Windows itself.
  Map<String, dynamic> sample();

  /// How the person is signed in: `state` (0 active, 4 disconnected),
  /// `protocol` (0 at the computer, 2 over Remote Desktop) and `client`,
  /// the name of the computer they connect from.
  Map<String, dynamic> session();
}

/// Runs hardware calls off the UI thread.
abstract class Backend {
  /// A pretend NUC: nothing reaches real hardware.
  bool get demo;

  /// Runs [task] with a [RawHw]. [task] must be a top-level or static
  /// function, because the real backend runs it in another isolate.
  ///
  /// With a [timeout], throws [HwTimeout] when no answer came in that time,
  /// so a firmware or driver call that hangs cannot hold up whoever asked.
  Future<T> run<A, T>(
    T Function(RawHw hw, A argument) task,
    A argument, {
    Duration? timeout,
  });

  /// Starts the app again as administrator. Returns false if Windows or the
  /// person said no.
  bool relaunchElevated(List<String> arguments);
}

String hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
