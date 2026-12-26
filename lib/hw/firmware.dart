import 'dart:typed_data';

import 'raw.dart';

/// What the firmware's first answer byte means.
String firmwareStatus(int status) => switch (status) {
  0x00 => 'ok',
  0xE1 => 'the firmware does not support this',
  0xE2 => 'the firmware does not have this light or device',
  0xE3 => 'the embedded controller did not answer',
  0xE4 => 'the firmware rejected the value',
  0xEF => 'the firmware reported an unexpected error',
  _ => 'the firmware answered 0x${status.toRadixString(16)}',
};

/// The firmware answered a call, and its answer was no.
class FirmwareRefusal extends HwException {
  FirmwareRefusal(int status)
    : super('That did not go through: ${firmwareStatus(status)}', status);

  /// Its answer byte.
  int get status => detail;
}

/// Calls a firmware method and returns its answer after the status byte.
/// Throws a [FirmwareRefusal] when the firmware says no.
Uint8List firmwareData(RawHw hw, String method, List<int> command) {
  final padded = [...command, 0, 0, 0, 0].sublist(0, 4);
  final answer = hw.wmiCall(method, padded);
  if (answer.isEmpty) {
    throw const HwException('The firmware gave an empty answer');
  }
  if (answer[0] != 0) throw FirmwareRefusal(answer[0]);
  return Uint8List.sublistView(answer, 1);
}

/// The same call, for answers that may fail without it being an error:
/// returns null when the method is missing or the firmware declines.
Uint8List? firmwareTry(RawHw hw, String method, List<int> command) {
  try {
    final answer = hw.wmiCall(method, command);
    return answer.isEmpty ? null : answer;
  } on HwException {
    return null;
  }
}

/// Little-endian value of up to three data bytes.
int littleEndian(List<int> bytes, [int count = 3]) {
  var value = 0;
  for (var i = 0; i < count && i < bytes.length; i++) {
    value |= bytes[i] << (8 * i);
  }
  return value;
}
