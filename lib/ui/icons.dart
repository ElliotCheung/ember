// Names follow the roles the app gives its icons, so a glyph is swapped here.
// ignore_for_file: constant_identifier_names
import 'package:flutter/widgets.dart' show IconData;
import 'package:paper_clay/icon_font.dart';

/// Phosphor Icons, regular weight: rounded line glyphs that sit with the warm
/// paper-and-clay look. The font comes with the paper_clay package
/// (fonts/Phosphor.ttf, MIT). One place maps the app's names to glyphs; the
/// comment on each one is its Phosphor name, to look a glyph up at
/// phosphoricons.com.
abstract final class AppIcons {
  /// lightbulb
  static const lights = IconData(0xe2dc, fontFamily: _font);

  /// fan
  static const cooling = IconData(0xe9f2, fontFamily: _font);

  /// pulse
  static const monitor = IconData(0xe000, fontFamily: _font);

  /// list-magnifying-glass
  static const report = IconData(0xebe0, fontFamily: _font);

  /// gear
  static const settings = IconData(0xe270, fontFamily: _font);

  /// magnifying-glass
  static const search = IconData(0xe30c, fontFamily: _font);

  /// arrows-clockwise
  static const refresh = IconData(0xe094, fontFamily: _font);

  /// floppy-disk
  static const save = IconData(0xe248, fontFamily: _font);

  /// copy
  static const copy = IconData(0xe1ca, fontFamily: _font);

  /// power
  static const power = IconData(0xe3da, fontFamily: _font);

  /// lightning
  static const lightning = IconData(0xe2de, fontFamily: _font);

  /// thermometer-simple
  static const temperature = IconData(0xe5cc, fontFamily: _font);

  /// cpu
  static const processor = IconData(0xe610, fontFamily: _font);

  /// graphics-card
  static const graphics = IconData(0xe612, fontFamily: _font);

  /// memory
  static const memory = IconData(0xe9c4, fontFamily: _font);

  /// hard-drives
  static const drives = IconData(0xe2a0, fontFamily: _font);

  /// clock
  static const clock = IconData(0xe19a, fontFamily: _font);

  /// shield-check
  static const admin = IconData(0xe40c, fontFamily: _font);

  /// shield-warning
  static const admin_needed = IconData(0xe412, fontFamily: _font);

  /// info
  static const info = IconData(0xe2ce, fontFamily: _font);

  /// warning
  static const warning = IconData(0xe4e0, fontFamily: _font);

  /// check
  static const check = IconData(0xe182, fontFamily: _font);

  /// palette
  static const appearance = IconData(0xe6c8, fontFamily: _font);

  /// moon
  static const dark = IconData(0xe330, fontFamily: _font);

  /// sun
  static const light = IconData(0xe472, fontFamily: _font);

  /// leaf
  static const quiet = IconData(0xe2da, fontFamily: _font);

  /// gauge
  static const balanced = IconData(0xe628, fontFamily: _font);

  /// snowflake
  static const cool = IconData(0xe5aa, fontFamily: _font);

  /// rocket-launch
  static const performance = IconData(0xe3fe, fontFamily: _font);

  /// prohibit
  static const off = IconData(0xe3de, fontFamily: _font);

  /// desktop-tower
  static const computer = IconData(0xe562, fontFamily: _font);

  /// x
  static const close = IconData(0xe4f6, fontFamily: _font);

  /// app-window
  static const window = IconData(0xe5da, fontFamily: _font);

  /// picture-in-picture
  static const widget = IconData(0xe64c, fontFamily: _font);

  /// monitor
  static const screen = IconData(0xe32e, fontFamily: _font);

  static const _font = iconFont;
}
