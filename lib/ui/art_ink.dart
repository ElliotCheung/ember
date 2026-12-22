import 'package:fluent_ui/fluent_ui.dart';

import 'theme.dart';

/// The few colours and sizes that are Ember's own, in one place.
///
/// Everything else comes from paper_clay's tokens. These are here because
/// nothing there says them: the paper and the amber of the cooling
/// drawings, and the colours the case's lights really are. A hex colour or
/// a bare `fontSize` anywhere else in Ember is a mistake.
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

  /// What the two-colour lights on the case really show.
  static const ledBlue = Color(0xFF2E7DFF);
  static const ledWhite = Color(0xFFFFFFFF);
  static const ledAmber = Color(0xFFFFB000);

  /// A colour the firmware gives as red, green and blue.
  static Color led(int rgb) => Color(0xFF000000 | rgb);

  /// Nothing at all: a surface that only takes clicks.
  static const clear = Color(0x00000000);

  /// The shadow under the sidebar when it lies over the page.
  static Color paneShadow({required bool dark}) =>
      dark ? const Color(0x66000000) : const Color(0x24000000);
}

/// Text sizes paper_clay 0.4.1 has no style for. paper_clay 0.5.0 names
/// the first (`context.small`); when Ember moves to that tag, use it and
/// drop this.
extension EmberType on BuildContext {
  /// A number in the desktop widget's facts: strong, a size under body.
  TextStyle get factValue => bodyStrong.copyWith(fontSize: 13);

  /// The hardware report: mono, set a little tighter than `mono` so a
  /// firmware answer fits a line.
  TextStyle get reportText => mono.copyWith(fontSize: 12.5, height: 1.45);
}
