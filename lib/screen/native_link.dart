import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../hw/native.dart';
import 'link.dart';

typedef _PortsC = Int32 Function(Pointer<Char>, Int32);
typedef _PortsD = int Function(Pointer<Char>, int);
typedef _OpenC =
    Int32 Function(Pointer<Utf8>, Int32, Pointer<Int32>, Pointer<Uint32>);
typedef _OpenD =
    int Function(Pointer<Utf8>, int, Pointer<Int32>, Pointer<Uint32>);
typedef _WriteC = Int32 Function(Int32, Pointer<Uint8>, Int32, Pointer<Uint32>);
typedef _WriteD = int Function(int, Pointer<Uint8>, int, Pointer<Uint32>);
typedef _ReadC =
    Int32 Function(
      Int32,
      Pointer<Uint8>,
      Int32,
      Int32,
      Pointer<Int32>,
      Pointer<Uint32>,
    );
typedef _ReadD =
    int Function(
      int,
      Pointer<Uint8>,
      int,
      int,
      Pointer<Int32>,
      Pointer<Uint32>,
    );
typedef _UsbOpenC =
    Int32 Function(Pointer<Utf8>, Pointer<Int32>, Pointer<Uint32>);
typedef _UsbOpenD =
    int Function(Pointer<Utf8>, Pointer<Int32>, Pointer<Uint32>);
typedef _HandleC = Int32 Function(Int32);
typedef _HandleD = int Function(int);
typedef _StartupC = Int32 Function(Int32, Pointer<Uint32>);
typedef _StartupD = int Function(int, Pointer<Uint32>);

String _why(int stage, int detail, [String driver = '']) {
  final words = stageMessage(stage);
  if (stage == -18) {
    // 5: access denied, which here too means someone else has it.
    if (detail == 5) {
      return '$words: another program is using it, perhaps the screen\'s '
          'own app';
    }
    final runs = driver.isEmpty
        ? 'Windows has no driver running it'
        : 'Windows runs it with the driver "$driver"';
    return driver.toUpperCase() == 'WINUSB'
        ? '$words (Windows error $detail)'
        : '$words. $runs, and Ember needs it to be Windows\' own WinUSB';
  }
  // 5: access denied, which for a serial port means someone else has it.
  if (stage == -16 && detail == 5) {
    return '$words: another program is using it, perhaps the screen\'s '
        'own app';
  }
  return detail == 0 ? words : '$words (Windows error $detail)';
}

/// The serial ports and plain USB devices of this computer, through
/// `ember_hw.dll`. The helper itself refuses to open anything that is not
/// a USB screen.
class NativeScreenBus implements ScreenBus {
  final DynamicLibrary _dll = NativeHw.library;

  /// The driver Windows runs each plain USB device with, by device id.
  final _drivers = <String, String>{};

  List<Map<String, dynamic>> _list(String function) => using((arena) {
    const capacity = 1 << 16;
    final buffer = arena<Uint8>(capacity).cast<Char>();
    final result = _dll.lookupFunction<_PortsC, _PortsD>(function)(
      buffer,
      capacity,
    );
    if (result != 0) throw LinkException(stageMessage(result));
    final list = jsonDecode(buffer.cast<Utf8>().toDartString()) as List;
    return list.cast<Map<String, dynamic>>();
  });

  @override
  List<ScreenPort> ports() {
    final found = [
      for (final port in _list('ember_serial_ports'))
        ScreenPort(
          '${port['name']}',
          id: '${port['id'] ?? ''}',
          label: '${port['label'] ?? ''}',
        ),
    ];
    _drivers.clear();
    for (final device in _list('ember_usb_screens')) {
      final id = '${device['id'] ?? ''}';
      _drivers[id] = '${device['driver'] ?? ''}';
      found.add(
        ScreenPort(
          'USB',
          id: id,
          label: '${device['label'] ?? ''}',
          path: '${device['path'] ?? id}',
        ),
      );
    }
    return found;
  }

  @override
  ScreenLink open(ScreenPort port, {bool flow = true}) => using((arena) {
    final handle = arena<Int32>();
    final detail = arena<Uint32>();
    if (port.kind == ScreenKind.large) {
      final result = _dll.lookupFunction<_UsbOpenC, _UsbOpenD>(
        'ember_usb_open',
      )(port.id.toNativeUtf8(allocator: arena), handle, detail);
      if (result != 0) {
        throw LinkException(
          _why(result, detail.value, _drivers[port.id] ?? ''),
        );
      }
      return _NativeLink(_dll, handle.value, 'usb');
    }
    final result = _dll.lookupFunction<_OpenC, _OpenD>('ember_serial_open')(
      port.name.toNativeUtf8(allocator: arena),
      flow ? 1 : 0,
      handle,
      detail,
    );
    if (result != 0) throw LinkException(_why(result, detail.value));
    return _NativeLink(_dll, handle.value, 'serial');
  });
}

/// An open wire. The helper has the same four calls for a serial port and
/// for a plain USB device, under two names: [_kind] is `serial` or `usb`.
class _NativeLink implements ScreenLink {
  final DynamicLibrary _dll;
  final int _handle;
  final String _kind;
  _NativeLink(this._dll, this._handle, this._kind);

  late final _write = _dll.lookupFunction<_WriteC, _WriteD>(
    'ember_${_kind}_write',
  );
  late final _read = _dll.lookupFunction<_ReadC, _ReadD>('ember_${_kind}_read');

  @override
  void write(Uint8List bytes) {
    if (bytes.isEmpty) return;
    final buffer = malloc<Uint8>(bytes.length);
    final detail = malloc<Uint32>();
    try {
      buffer.asTypedList(bytes.length).setAll(0, bytes);
      final result = _write(_handle, buffer, bytes.length, detail);
      if (result != 0) throw LinkException(_why(result, detail.value));
    } finally {
      malloc.free(buffer);
      malloc.free(detail);
    }
  }

  @override
  Uint8List read(int count, Duration timeout) => using((arena) {
    final buffer = arena<Uint8>(count);
    final length = arena<Int32>();
    final detail = arena<Uint32>();
    final result = _read(
      _handle,
      buffer,
      count,
      timeout.inMilliseconds,
      length,
      detail,
    );
    if (result != 0) throw LinkException(_why(result, detail.value));
    return Uint8List.fromList(buffer.asTypedList(length.value));
  });

  @override
  void clearInput() {
    final result = _dll.lookupFunction<_HandleC, _HandleD>(
      'ember_${_kind}_clear',
    )(_handle);
    // A plain USB pipe that will not be emptied is still worth trying.
    if (result != 0 && _kind == 'serial') {
      throw LinkException(stageMessage(result));
    }
  }

  @override
  void close() {
    _dll.lookupFunction<_HandleC, _HandleD>('ember_${_kind}_close')(_handle);
  }
}

/// Whether the screen part of Ember starts when this person signs in: one
/// value under their own `Run` key in the registry. [action] 0 asks, 1
/// turns it on, 2 turns it off; the answer is how it stands afterwards.
bool nativeScreenStartup(int action) => using((arena) {
  final detail = arena<Uint32>();
  final result = NativeHw.library.lookupFunction<_StartupC, _StartupD>(
    'ember_screen_startup',
  )(action, detail);
  if (result < 0) {
    throw LinkException(
      'Windows would not change what starts at sign-in '
      '(error ${detail.value})',
    );
  }
  return result == 1;
});
