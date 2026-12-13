import 'dart:io';
import 'dart:typed_data';

final _crcTable = () {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xedb88320 ^ (c >> 1) : c >> 1;
    }
    table[n] = c;
  }
  return table;
}();

int _crc(List<int> bytes) {
  var c = 0xffffffff;
  for (final byte in bytes) {
    c = _crcTable[(c ^ byte) & 0xff] ^ (c >> 8);
  }
  return c ^ 0xffffffff;
}

const _signature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

void _chunk(BytesBuilder out, String type, List<int> data) {
  final head = ByteData(4)..setUint32(0, data.length);
  final typed = [...type.codeUnits, ...data];
  final tail = ByteData(4)..setUint32(0, _crc(typed));
  out
    ..add(head.buffer.asUint8List())
    ..add(typed)
    ..add(tail.buffer.asUint8List());
}

/// A picture of red, green, blue, alpha bytes as a PNG file, eight bits a
/// channel with the alpha kept: the form the 5.2-inch screen is known to
/// take. Every row is stored unfiltered, which is plenty for flat drawings.
Uint8List encodePng(Uint8List rgba, int width, int height, {int level = 6}) {
  if (rgba.length != width * height * 4) {
    throw ArgumentError('The picture is not $width by $height');
  }
  final row = width * 4;
  final raw = Uint8List((row + 1) * height);
  for (var y = 0; y < height; y++) {
    raw.setRange(y * (row + 1) + 1, (y + 1) * (row + 1), rgba, y * row);
  }
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  final out = BytesBuilder()..add(_signature);
  _chunk(out, 'IHDR', header.buffer.asUint8List());
  _chunk(out, 'IDAT', ZLibEncoder(level: level).convert(raw));
  _chunk(out, 'IEND', const []);
  return out.toBytes();
}

/// Reads back a PNG made by [encodePng]: the pretend screen's side of it.
/// Anything else (another colour form, filtered rows) is refused.
({Uint8List rgba, int width, int height}) decodePng(Uint8List png) {
  if (png.length < 8 ||
      !List.generate(8, (i) => png[i] == _signature[i]).every((ok) => ok)) {
    throw const FormatException('Not a PNG');
  }
  final view = ByteData.sublistView(png);
  var width = 0, height = 0;
  final packed = BytesBuilder();
  for (var at = 8; at + 12 <= png.length;) {
    final length = view.getUint32(at);
    final type = String.fromCharCodes(png, at + 4, at + 8);
    final data = Uint8List.sublistView(png, at + 8, at + 8 + length);
    if (view.getUint32(at + 8 + length) !=
        _crc(Uint8List.sublistView(png, at + 4, at + 8 + length))) {
      throw const FormatException('A damaged PNG');
    }
    if (type == 'IHDR') {
      width = view.getUint32(at + 8);
      height = view.getUint32(at + 12);
      if (data[8] != 8 || data[9] != 6 || data[12] != 0) {
        throw const FormatException('Not an eight-bit RGBA PNG');
      }
    } else if (type == 'IDAT') {
      packed.add(data);
    }
    at += 12 + length;
  }
  final raw = ZLibDecoder().convert(packed.toBytes());
  final row = width * 4;
  if (raw.length != (row + 1) * height) {
    throw const FormatException('The PNG is not the size it says');
  }
  final rgba = Uint8List(row * height);
  for (var y = 0; y < height; y++) {
    if (raw[y * (row + 1)] != 0) {
      throw const FormatException('A filtered PNG row');
    }
    rgba.setRange(y * row, (y + 1) * row, raw, y * (row + 1) + 1);
  }
  return (rgba: rgba, width: width, height: height);
}
