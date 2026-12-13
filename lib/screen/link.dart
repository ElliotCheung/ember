import 'dart:typed_data';

/// The two screens Ember can draw on. They share a maker and nothing
/// else: the small one is a serial port, the large one a plain USB device.
enum ScreenKind {
  /// The 3.5-inch screen: 480 by 320 on its side, over a serial port.
  small(480, 320, '3.5-inch'),

  /// The 5.2-inch screen: 1280 by 720 on its side, over plain USB.
  large(1280, 720, '5.2-inch');

  /// The picture's size with the screen lying on its side.
  final int width, height;
  final String label;
  const ScreenKind(this.width, this.height, this.label);
}

/// Something a screen could be behind: a serial port Windows lists, or a
/// plain USB device, with what the device says of itself.
class ScreenPort {
  /// The port's name, such as `COM5`; `USB` for a plain USB device.
  final String name;

  /// The device's instance id, such as
  /// `USB\VID_1A86&PID_5722\USB35INCHIPSV2`.
  final String id;

  /// What Windows calls it.
  final String label;

  /// For a plain USB device, the path Windows opens it by.
  final String path;
  const ScreenPort(this.name, {this.id = '', this.label = '', this.path = ''});

  static final _usb = RegExp(
    r'VID_([0-9A-F]{4})&PID_([0-9A-F]{4})',
    caseSensitive: false,
  );

  int? get vid => _part(1);
  int? get pid => _part(2);
  int? _part(int group) {
    final match = _usb.firstMatch(id);
    return match == null ? null : int.parse(match.group(group)!, radix: 16);
  }

  /// The serial number the device gives: the last part of its id, unless
  /// Windows made that part up (those hold an `&`).
  String get serial {
    final last = id.split('\\').last;
    return last.contains('&') ? '' : last;
  }

  /// Which screen this is, or null when it is something else. The small
  /// one is known by its serial number or its USB maker and product
  /// numbers; the large one by its USB numbers alone, and it is never a
  /// serial port.
  ScreenKind? get kind {
    if (path.isNotEmpty) {
      return vid == 0x1cbe && pid == 0x0050 ? ScreenKind.large : null;
    }
    final small =
        const {
          'USB35INCHIPSV2',
          'USB35INCHIPS',
        }.contains(serial.toUpperCase()) ||
        (vid == 0x1a86 && pid == 0x5722);
    return small ? ScreenKind.small : null;
  }

  bool get isScreen => kind != null;
}

/// The wire could not be written to or read from.
class LinkException implements Exception {
  final String message;
  const LinkException(this.message);
  @override
  String toString() => message;
}

/// The wire to a screen: a serial port, or a USB device's two pipes. Every
/// call blocks until done or timed out.
abstract class ScreenLink {
  void write(Uint8List bytes);

  /// Up to [count] bytes, fewer if they do not arrive within [timeout].
  Uint8List read(int count, Duration timeout);

  /// Drops whatever the screen sent that nobody has read.
  void clearInput();

  void close();
}

/// Where screens are found and opened: the real computer, or a pretend one.
abstract class ScreenBus {
  List<ScreenPort> ports();

  /// Opens [port]. A serial port is opened at 115200 baud, and [flow] asks
  /// for RTS/CTS flow control, which is how the maker's own program opens
  /// the small screens; a plain USB device has no such choice.
  ScreenLink open(ScreenPort port, {bool flow = true});
}
