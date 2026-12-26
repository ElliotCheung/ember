import 'package:fluent_ui/fluent_ui.dart';

import 'theme.dart';

/// The few colours and sizes that are Ember's own, in one place.
///
/// Everything else comes from paper_clay's tokens. These are here because
/// nothing there says them: the paper and the amber of the cooling
/// drawings, the greys of the case, and the colours its lights really are. A
/// hex colour or a bare `fontSize` anywhere else in Ember is a mistake, but
/// for the USB screen's picture, which is drawn with no theme at all.
abstract final class ArtInk {
  /// The ink line of every drawing: the theme's own ink, so a drawing and
  /// the words beside it are one colour.
  static Color of(BuildContext context) => context.res.textFillColorPrimary;

  /// A fan blade at rest: paper a shade warmer than the card it lies on.
  static Color blade(BuildContext context) =>
      context.dark ? _bladeDark : _blade;
  static const _blade = Color(0xFFE9DFCB), _bladeDark = Color(0xFFD8CDB8);

  /// The thermometer below 65 °C. From there it is the accent, and from
  /// 85 °C the theme's red.
  static const mild = Color(0xFFE3B657);

  /// The thermometer's glass, behind the mercury.
  static Color glass({required bool dark}) => dark ? _glassDark : _glass;
  static const _glass = Color(0xFFF1EADB), _glassDark = Color(0x24F3F1EA);

  /// The case: its lid, its front and its feet, the shadow under it, and a
  /// light that is dark.
  static Color lid({required bool dark}) =>
      Color(dark ? 0xFF5D5A55 : 0xFF98938A);
  static Color front({required bool dark}) =>
      Color(dark ? 0xFF4A4743 : 0xFF7E7971);
  static Color feet({required bool dark}) =>
      Color(dark ? 0xFF22211F : 0xFF5F5B55);
  static Color shadow({required bool dark}) =>
      Color(dark ? 0x59000000 : 0x241F1E1B);
  static Color unlit({required bool dark}) =>
      Color(dark ? 0xFF2B2A28 : 0xFF57534D);

  /// What the two-colour lights on the case really show.
  static const ledBlue = Color(0xFF2E7DFF);
  static const ledWhite = Color(0xFFFFFFFF);
  static const ledAmber = Color(0xFFFFB000);

  /// Where a light starts that goes from green to red by itself.
  static const ledGreen = Color(0xFF00C853);

  /// A colour the firmware gives as red, green and blue.
  static Color led(int rgb) => Color(0xFF000000 | rgb);
}

/// Text styles that are Ember's own, each built on the nearest one
/// paper_clay has.
extension EmberType on BuildContext {
  /// A number in the desktop widget's facts: paper_clay's `small`, a size
  /// under body, in the weight of `bodyStrong`.
  TextStyle get factValue => small.copyWith(fontWeight: bodyStrong.fontWeight);

  /// The hardware report: mono, set a little tighter than `mono` so a
  /// firmware answer fits a line.
  TextStyle get reportText => mono.copyWith(fontSize: 12.5, height: 1.45);
}
