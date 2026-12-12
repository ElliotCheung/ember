import 'package:fluent_ui/fluent_ui.dart';

export 'icons.dart';

/// The design language shared by folio and imprint: warm paper surfaces,
/// near-black warm ink, one clay accent, serif headings over a plain sans
/// body, hairline borders instead of bevels and shadows. This file is kept
/// identical in both apps.
///
/// Every font is one Windows ships, so nothing is bundled or downloaded.
const _text = 'Segoe UI Variable Text';
const _textFallback = ['Segoe UI', 'Microsoft YaHei UI', 'Microsoft YaHei'];
const _heading = 'Georgia';
const _headingFallback = [
  'Cambria',
  'Microsoft YaHei UI',
  'Microsoft YaHei',
  'Segoe UI',
];

/// The one accent, a muted clay. It does not follow the Windows accent: the
/// warm surfaces are tuned to it.
///
/// Light mode fills with `dark` (white text on it reads at 5:1), dark mode
/// with `lighter` under dark text.
final AccentColor clay = AccentColor.swatch(const {
  'darkest': Color(0xff7a3a22),
  'darker': Color(0xff96472b),
  'dark': Color(0xffae5435),
  'normal': Color(0xffc96a4b),
  'light': Color(0xffd98466),
  'lighter': Color(0xffe59c80),
  'lightest': Color(0xfff0bfab),
});

/// The surfaces and inks of one brightness.
class _Palette {
  /// Window chrome: title bar, navigation rail, the base behind the content.
  final Color chrome;

  /// The content layer pages sit on.
  final Color page;

  /// Cards, buttons and fields raised on the page; flyouts and dialogs.
  final Color raised;

  /// A step below [chrome]: wells and pressed fills.
  final Color sunken;

  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color inkDisabled;

  /// Text on an accent fill.
  final Color onAccent;

  /// Hairlines: card and control outlines, and the fainter rule.
  final Color stroke;
  final Color rule;

  final Color ok;
  final Color okSoft;
  final Color warn;
  final Color warnSoft;
  final Color bad;
  final Color badSoft;

  const _Palette({
    required this.chrome,
    required this.page,
    required this.raised,
    required this.sunken,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.inkDisabled,
    required this.onAccent,
    required this.stroke,
    required this.rule,
    required this.ok,
    required this.okSoft,
    required this.warn,
    required this.warnSoft,
    required this.bad,
    required this.badSoft,
  });

  static const light = _Palette(
    chrome: Color(0xfff4f2ec),
    page: Color(0xfffaf8f3),
    raised: Color(0xfffffdfa),
    sunken: Color(0xffece9e1),
    ink: Color(0xff1f1e1b),
    ink2: Color(0xff5f5d57),
    ink3: Color(0xff7d7a72),
    inkDisabled: Color(0xffaca9a0),
    onAccent: Color(0xffffffff),
    stroke: Color(0x241f1e1b),
    rule: Color(0x171f1e1b),
    ok: Color(0xff2f6b3f),
    okSoft: Color(0xffe3efdf),
    warn: Color(0xff8a5a00),
    warnSoft: Color(0xfff8edd0),
    bad: Color(0xffb4372b),
    badSoft: Color(0xfff9e3de),
  );

  static const dark = _Palette(
    chrome: Color(0xff1c1b19),
    page: Color(0xff252422),
    raised: Color(0xff2e2d2a),
    sunken: Color(0xff171614),
    ink: Color(0xfff3f1ea),
    ink2: Color(0xffbebbb1),
    ink3: Color(0xff96938a),
    inkDisabled: Color(0xff6b6963),
    onAccent: Color(0xff1c1b19),
    stroke: Color(0x1ffffaf0),
    rule: Color(0x14fffaf0),
    ok: Color(0xff8cc79a),
    okSoft: Color(0xff25352a),
    warn: Color(0xffe6be5a),
    warnSoft: Color(0xff3b3220),
    bad: Color(0xfff0958a),
    badSoft: Color(0xff402723),
  );

  static _Palette of(Brightness brightness) =>
      brightness == Brightness.light ? light : dark;
}

/// The window frame's colour for each brightness. The Windows runner paints
/// its title bar the same (`win32_window.cpp`), so the window reads as one
/// surface.
Color chromeColor(Brightness brightness) => _Palette.of(brightness).chrome;

ResourceDictionary _resources(Brightness brightness) {
  final p = _Palette.of(brightness);
  if (brightness == Brightness.light) {
    return ResourceDictionary.light(
      textFillColorPrimary: p.ink,
      textFillColorSecondary: p.ink2,
      textFillColorTertiary: p.ink3,
      textFillColorDisabled: p.inkDisabled,
      accentTextFillColorDisabled: p.inkDisabled,
      textOnAccentFillColorPrimary: p.onAccent,
      controlFillColorDefault: p.raised,
      controlFillColorSecondary: const Color(0xfff6f3ed),
      controlFillColorTertiary: const Color(0xfff0ede5),
      controlFillColorInputActive: p.raised,
      controlSolidFillColorDefault: p.raised,
      subtleFillColorSecondary: const Color(0x0f1f1e1b),
      subtleFillColorTertiary: const Color(0x091f1e1b),
      controlAltFillColorSecondary: const Color(0x091f1e1b),
      controlAltFillColorTertiary: const Color(0x121f1e1b),
      controlAltFillColorQuarternary: const Color(0x1c1f1e1b),
      controlStrokeColorDefault: p.stroke,
      controlStrokeColorSecondary: p.stroke,
      controlStrongStrokeColorDefault: p.ink3,
      controlStrongFillColorDefault: p.ink3,
      cardStrokeColorDefault: p.stroke,
      cardStrokeColorDefaultSolid: const Color(0xffe4e0d7),
      surfaceStrokeColorFlyout: p.stroke,
      dividerStrokeColorDefault: p.rule,
      focusStrokeColorOuter: p.ink,
      cardBackgroundFillColorDefault: p.raised,
      cardBackgroundFillColorSecondary: const Color(0xfff6f3ed),
      cardBackgroundFillColorTertiary: p.raised,
      layerFillColorDefault: p.page,
      layerFillColorAlt: p.raised,
      layerOnMicaBaseAltFillColorDefault: p.raised,
      layerOnMicaBaseAltFillColorSecondary: const Color(0x0f1f1e1b),
      layerOnMicaBaseAltFillColorTertiary: p.page,
      solidBackgroundFillColorBase: p.chrome,
      solidBackgroundFillColorSecondary: p.sunken,
      solidBackgroundFillColorTertiary: p.page,
      solidBackgroundFillColorQuarternary: p.raised,
      solidBackgroundFillColorQuinary: p.raised,
      solidBackgroundFillColorSenary: p.raised,
      solidBackgroundFillColorTransparent: p.chrome.withValues(alpha: 0),
      solidBackgroundFillColorBaseAlt: const Color(0xffdcd8ce),
      systemFillColorSuccess: p.ok,
      systemFillColorCaution: p.warn,
      systemFillColorCritical: p.bad,
      systemFillColorSolidNeutral: p.ink3,
      systemFillColorAttentionBackground: const Color(0xfff6f3ed),
      systemFillColorSuccessBackground: p.okSoft,
      systemFillColorCautionBackground: p.warnSoft,
      systemFillColorCriticalBackground: p.badSoft,
      systemFillColorSolidAttentionBackground: const Color(0xfff6f3ed),
      systemFillColorSolidNeutralBackground: p.chrome,
    );
  }
  return ResourceDictionary.dark(
    textFillColorPrimary: p.ink,
    textFillColorSecondary: p.ink2,
    textFillColorTertiary: p.ink3,
    textFillColorDisabled: p.inkDisabled,
    accentTextFillColorDisabled: p.inkDisabled,
    textOnAccentFillColorPrimary: p.onAccent,
    textOnAccentFillColorSecondary: p.onAccent.withValues(alpha: .7),
    controlFillColorDefault: const Color(0xff35332f),
    controlFillColorSecondary: const Color(0xff3c3a36),
    controlFillColorTertiary: const Color(0xff312f2c),
    controlFillColorInputActive: p.chrome,
    controlSolidFillColorDefault: const Color(0xff45433f),
    controlStrokeColorDefault: p.stroke,
    controlStrokeColorSecondary: p.stroke,
    controlStrongStrokeColorDefault: p.ink3,
    controlStrongFillColorDefault: p.ink3,
    cardStrokeColorDefault: p.stroke,
    cardStrokeColorDefaultSolid: const Color(0xff3a3834),
    surfaceStrokeColorFlyout: p.stroke,
    dividerStrokeColorDefault: p.rule,
    focusStrokeColorOuter: p.ink,
    cardBackgroundFillColorDefault: p.raised,
    cardBackgroundFillColorSecondary: const Color(0xff2a2926),
    cardBackgroundFillColorTertiary: const Color(0xff35332f),
    layerFillColorDefault: p.page,
    layerFillColorAlt: p.raised,
    layerOnMicaBaseAltFillColorDefault: p.raised,
    layerOnMicaBaseAltFillColorTertiary: p.raised,
    solidBackgroundFillColorBase: p.chrome,
    solidBackgroundFillColorSecondary: p.sunken,
    solidBackgroundFillColorTertiary: p.page,
    solidBackgroundFillColorQuarternary: p.raised,
    solidBackgroundFillColorQuinary: const Color(0xff35332f),
    solidBackgroundFillColorSenary: const Color(0xff3a3834),
    solidBackgroundFillColorTransparent: p.chrome.withValues(alpha: 0),
    solidBackgroundFillColorBaseAlt: const Color(0xff0f0e0d),
    systemFillColorSuccess: p.ok,
    systemFillColorCaution: p.warn,
    systemFillColorCritical: p.bad,
    systemFillColorSolidNeutral: p.ink3,
    systemFillColorSuccessBackground: p.okSoft,
    systemFillColorCautionBackground: p.warnSoft,
    systemFillColorCriticalBackground: p.badSoft,
    systemFillColorSolidAttentionBackground: p.raised,
    systemFillColorSolidNeutralBackground: p.raised,
  );
}

/// The type ramp: WinUI's sizes and line heights, so layouts keep their
/// rhythm, with headings in a regular-weight serif instead of semibold sans.
Typography _ramp(Brightness brightness, Color ink) {
  final base = Typography.fromBrightness(brightness: brightness, color: ink);
  TextStyle sans(
    TextStyle? from,
    double size,
    double line, {
    FontWeight weight = FontWeight.w400,
  }) => from!.copyWith(
    fontFamily: _text,
    fontFamilyFallback: _textFallback,
    fontSize: size,
    height: line / size,
    fontWeight: weight,
  );
  TextStyle serif(TextStyle? from, double size, double line) => from!.copyWith(
    fontFamily: _heading,
    fontFamilyFallback: _headingFallback,
    fontSize: size,
    height: line / size,
    fontWeight: FontWeight.w400,
    letterSpacing: size >= 28 ? -.2 : 0,
  );
  return Typography.raw(
    display: serif(base.display, 68, 92),
    titleLarge: serif(base.titleLarge, 40, 52),
    title: serif(base.title, 28, 36),
    subtitle: serif(base.subtitle, 20, 28),
    bodyLarge: sans(base.bodyLarge, 18, 24),
    bodyStrong: sans(base.bodyStrong, 14, 20, weight: FontWeight.w600),
    body: sans(base.body, 14, 20),
    caption: sans(base.caption, 12, 16),
  );
}

/// A flat outlined button: a hairline instead of WinUI's bevelled edge.
ButtonStyle _quietButton(_Palette p, ResourceDictionary res) => ButtonStyle(
  shape: WidgetStateProperty.resolveWith(
    (states) => RoundedRectangleBorder(
      borderRadius: Metrics.controlRadius,
      side: BorderSide(color: states.isDisabled ? p.rule : p.stroke),
    ),
  ),
  backgroundColor: WidgetStateProperty.resolveWith(
    (states) => states.isDisabled
        ? res.controlFillColorDisabled
        : states.isPressed
        ? res.controlFillColorTertiary
        : states.isHovered
        ? res.controlFillColorSecondary
        : res.controlFillColorDefault,
  ),
  foregroundColor: WidgetStateProperty.resolveWith(
    (states) => states.isDisabled
        ? p.inkDisabled
        : states.isPressed
        ? p.ink2
        : p.ink,
  ),
);

/// The one filled button: solid clay, a shade deeper on hover and press.
ButtonStyle _filledButton(Brightness brightness, _Palette p) {
  final light = brightness == Brightness.light;
  return ButtonStyle(
    shape: const WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: Metrics.controlRadius),
    ),
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.isDisabled
          ? p.inkDisabled.withValues(alpha: .45)
          : states.isPressed
          ? (light ? clay.darkest : clay.normal)
          : states.isHovered
          ? (light ? clay.darker : clay.light)
          : (light ? clay.dark : clay.lighter),
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.isDisabled
          ? (light ? p.raised : p.ink3)
          : p.onAccent.withValues(alpha: states.isPressed ? .8 : 1),
    ),
  );
}

/// A toggle that is on: a clay tint and clay glyph, quieter than a fill, so
/// a row of toggles does not compete with the page's one filled button.
ButtonStyle _checkedToggle(Brightness brightness, _Palette p) {
  final tone = clay.defaultBrushFor(brightness);
  Color tint(double alpha) =>
      Color.alphaBlend(tone.withValues(alpha: alpha), p.raised);
  return ButtonStyle(
    shape: WidgetStateProperty.resolveWith(
      (states) => RoundedRectangleBorder(
        borderRadius: Metrics.controlRadius,
        side: BorderSide(
          color: states.isDisabled ? p.rule : tone.withValues(alpha: .45),
        ),
      ),
    ),
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.isDisabled
          ? p.raised
          : states.isPressed
          ? tint(.26)
          : states.isHovered
          ? tint(.2)
          : tint(.14),
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.isDisabled ? p.inkDisabled : tone,
    ),
  );
}

/// The app's theme for one brightness.
FluentThemeData buildTheme(Brightness brightness) {
  final p = _Palette.of(brightness);
  final res = _resources(brightness);
  final type = _ramp(brightness, p.ink);
  const rounded = WidgetStatePropertyAll<ShapeBorder>(
    RoundedRectangleBorder(borderRadius: Metrics.controlRadius),
  );
  return FluentThemeData(
    brightness: brightness,
    accentColor: clay,
    visualDensity: VisualDensity.standard,
    resources: res,
    typography: type,
    scaffoldBackgroundColor: p.page,
    micaBackgroundColor: p.chrome,
    acrylicBackgroundColor: p.raised,
    acrylicFallbackColor: p.raised,
    menuColor: p.raised,
    cardColor: p.raised,
    inactiveColor: p.ink,
    inactiveBackgroundColor: p.sunken,
    selectionColor: clay.lightest.withValues(
      alpha: brightness == Brightness.light ? .7 : .35,
    ),
    iconTheme: IconThemeData(color: p.ink, size: 18),
    focusTheme: const FocusThemeData(glowFactor: 0),
    buttonTheme: ButtonThemeData(
      defaultButtonStyle: _quietButton(p, res),
      filledButtonStyle: _filledButton(brightness, p),
      iconButtonStyle: ButtonStyle(
        shape: rounded,
        // A disabled icon button is a dimmed glyph, with no plate under it.
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.isDisabled
              ? res.subtleFillColorTransparent
              : states.isPressed
              ? res.subtleFillColorTertiary
              : states.isHovered
              ? res.subtleFillColorSecondary
              : res.subtleFillColorTransparent,
        ),
      ),
      hyperlinkButtonStyle: const ButtonStyle(shape: rounded),
    ),
    toggleButtonTheme: ToggleButtonThemeData(
      checkedButtonStyle: _checkedToggle(brightness, p),
      uncheckedButtonStyle: _quietButton(p, res),
    ),
    dialogTheme: ContentDialogThemeData(
      decoration: BoxDecoration(
        color: p.raised,
        borderRadius: Metrics.overlayRadius,
        border: Border.all(color: p.stroke),
        boxShadow: const [
          BoxShadow(
            color: Color(0x29000000),
            blurRadius: 40,
            offset: Offset(0, 16),
          ),
        ],
      ),
      actionsDecoration: BoxDecoration(
        color: p.page,
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(Metrics.overlay),
        ),
      ),
      barrierColor: const Color(0x661c1b19),
      titleStyle: type.subtitle,
    ),
    tooltipTheme: TooltipThemeData(
      textStyle: type.caption!.copyWith(color: p.ink),
      decoration: BoxDecoration(
        color: p.raised,
        borderRadius: Metrics.controlRadius,
        border: Border.all(color: p.stroke),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1f000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
    ),
  );
}

/// Geometry: in-page controls use the control radius, cards and panels the
/// card one, and top-level surfaces (the content layer, flyouts, dialogs)
/// the overlay one.
abstract final class Metrics {
  static const control = 6.0;
  static const card = 10.0;
  static const overlay = 12.0;
  static const BorderRadius controlRadius = BorderRadius.all(
    Radius.circular(control),
  );
  static const BorderRadius cardRadius = BorderRadius.all(
    Radius.circular(card),
  );
  static const BorderRadius overlayRadius = BorderRadius.all(
    Radius.circular(overlay),
  );

  /// Page gutters and the widest content column.
  static const pageGutter = 40.0;
  static const pageMaxWidth = 1000.0;

  /// Spacing between cards in a group, and before a group's header.
  static const cardGap = 8.0;
  static const groupGap = 32.0;
}

/// Semantic colours from the theme's resource dictionary, so every state
/// colour switches with the theme together with its surface.
extension Tokens on BuildContext {
  FluentThemeData get fluent => FluentTheme.of(this);
  ResourceDictionary get res => FluentTheme.of(this).resources;
  bool get dark => FluentTheme.of(this).brightness == Brightness.dark;
  Color get accent => FluentTheme.of(
    this,
  ).accentColor.defaultBrushFor(FluentTheme.of(this).brightness);
  Color get accentSoft => accent.withValues(alpha: dark ? .16 : .10);
  Color get onAccent => res.textOnAccentFillColorPrimary;
  Color get ok => res.systemFillColorSuccess;
  Color get okSoft => res.systemFillColorSuccessBackground;
  Color get warn => res.systemFillColorCaution;
  Color get warnSoft => res.systemFillColorCautionBackground;
  Color get bad => res.systemFillColorCritical;
  Color get badSoft => res.systemFillColorCriticalBackground;
  Color get text2 => res.textFillColorSecondary;
  Color get text3 => res.textFillColorTertiary;
  Color get stroke => res.cardStrokeColorDefault;
  Color get divider => res.dividerStrokeColorDefault;
  Color get chrome => res.solidBackgroundFillColorBase;
  Color get layer => res.layerFillColorDefault;
  Color get card => res.cardBackgroundFillColorDefault;
  Color get subtle => res.subtleFillColorSecondary;

  /// Paper stays paper in both themes; dark mode only dims it slightly.
  Color get paper => dark ? const Color(0xffe8e5dd) : const Color(0xfffbf9f4);
  Color get agentMark =>
      dark ? const Color(0xffe3b657) : const Color(0xff8a6410);
  Color get agentSoft =>
      dark ? const Color(0x33e3b657) : const Color(0xfff8edd0);

  TextStyle get caption => FluentTheme.of(
    this,
  ).typography.caption!.copyWith(color: res.textFillColorSecondary);
  TextStyle get body => FluentTheme.of(this).typography.body!;
  TextStyle get bodySecondary => body.copyWith(color: text2);
  TextStyle get bodyStrong => FluentTheme.of(this).typography.bodyStrong!;
  TextStyle get bodyLarge => FluentTheme.of(this).typography.bodyLarge!;
  TextStyle get subtitle => FluentTheme.of(this).typography.subtitle!;
  TextStyle get titleStyle => FluentTheme.of(this).typography.title!;
  TextStyle get mono => FluentTheme.of(this).typography.body!.copyWith(
    fontFamily: 'Cascadia Mono',
    fontFamilyFallback: const ['Consolas', 'Courier New'],
    fontSize: 13,
  );

  /// Storage keys such as ALBUM or LABEL · PUBLISHER beside a field name.
  TextStyle get tagKey => caption.copyWith(letterSpacing: .3);
}
