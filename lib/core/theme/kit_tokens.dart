import 'package:flutter/material.dart';

/// Corner radii of the kit.
abstract final class KitRadius {
  static const card = 24.0;
  static const panel = 26.0;
  static const dialog = 26.0;
  static const menu = 22.0;
  static const menuButton = 16.0;
  static const fab = 19.0;
  static const tile = 15.0;
  static const button = 15.0;
  static const ghost = 12.0;
  static const rows = 16.0;
  static const row = 12.0;
  static const lifted = 14.0;
  static const block = 16.0;
  static const back = 13.0;
  static const panelBack = 11.0;
  static const input = 14.0;
  static const toast = 17.0;
  static const notice = 19.0;
  static const noticeButton = 14.0;
  static const dialogButton = 13.0;
  static const track = 16.0;
  static const plate = 12.0;
  static const templates = 17.0;
  static const pill = 999.0;
}

/// Sizes shared by the kit and the deck.
abstract final class KitSize {
  static const target = 44.0;
  static const fab = 56.0;
  static const tile = 44.0;
  static const row = 57.0;
  static const header = 68.0;
  static const icon = 24.0;
  static const fabGap = 12.0;
}

/// Colours of the new look; [KitTokens.light] and [KitTokens.dark] are the only
/// places with raw values. Text styles and shadows are built from them.
@immutable
class KitTokens extends ThemeExtension<KitTokens> {
  const KitTokens({
    required this.brightness,
    required this.ground,
    required this.groupBed,
    required this.card,
    required this.raised,
    required this.panel,
    required this.soft,
    required this.chip,
    required this.track,
    required this.pressedRaised,
    required this.ink,
    required this.rowText,
    required this.inkBody,
    required this.inkSoft,
    required this.muted,
    required this.faint,
    required this.boughtText,
    required this.lockedText,
    required this.sendIdle,
    required this.accent,
    required this.cardBorder,
    required this.border,
    required this.borderSoft,
    required this.divider,
    required this.pressed,
    required this.focusBorder,
    required this.toggleOff,
    required this.toggleOn,
    required this.knob,
    required this.scrim,
    required this.dialogScrim,
    required this.shade,
    required this.shadeFactor,
  });

  static const _lineRgb = Color(0xFF0F172A);

  static final light = KitTokens(
    brightness: Brightness.light,
    ground: const Color(0xFFECEEF2),
    groupBed: const Color(0xFFE9ECF2),
    card: const Color(0xFFFFFFFF),
    raised: const Color(0xFFFFFFFF),
    panel: const Color(0xFFF7F8FB),
    soft: const Color(0xFFF5F6F9),
    chip: const Color(0xFFF2F4F7),
    track: const Color(0xFFE9ECF1),
    pressedRaised: const Color(0xFFF9FAFC),
    ink: const Color(0xFF18181B),
    rowText: const Color(0xFF1F2937),
    inkBody: const Color(0xFF18181B).withValues(alpha: 0.66),
    inkSoft: const Color(0xFF18181B).withValues(alpha: 0.58),
    muted: const Color(0xFF1F2937).withValues(alpha: 0.48),
    faint: const Color(0xFF18181B).withValues(alpha: 0.38),
    boughtText: const Color(0xFF1F2937).withValues(alpha: 0.5),
    lockedText: const Color(0xFF1F2937).withValues(alpha: 0.42),
    sendIdle: const Color(0xFF18181B).withValues(alpha: 0.22),
    accent: const Color(0xFFF7993E),
    cardBorder: _lineRgb.withValues(alpha: 0.08),
    border: _lineRgb.withValues(alpha: 0.07),
    borderSoft: _lineRgb.withValues(alpha: 0.06),
    divider: _lineRgb.withValues(alpha: 0.06),
    pressed: _lineRgb.withValues(alpha: 0.05),
    focusBorder: const Color(0xFF18181B).withValues(alpha: 0.32),
    toggleOff: const Color(0xFF18181B).withValues(alpha: 0.18),
    toggleOn: const Color(0xFF18181B),
    knob: const Color(0xFFFFFFFF),
    scrim: _lineRgb.withValues(alpha: 0.18),
    dialogScrim: _lineRgb.withValues(alpha: 0.22),
    shade: _lineRgb,
    shadeFactor: 1,
  );

  /// Neutral greys of the dark style with a thin light rim; raised things are
  /// lighter than what they lie on, because shadows barely show on a dark page.
  static final dark = KitTokens(
    brightness: Brightness.dark,
    ground: const Color(0xFF161618),
    groupBed: const Color(0xFF1A1A1D),
    card: const Color(0xFF242529),
    raised: const Color(0xFF303136),
    panel: const Color(0xFF222327),
    soft: const Color(0xFF1E1F22),
    chip: const Color(0xFF36373D),
    track: const Color(0xFF19191C),
    pressedRaised: const Color(0xFF393A40),
    ink: const Color(0xFFECEDEF),
    rowText: const Color(0xFFECEDEF),
    inkBody: const Color(0xFFC4C6CA),
    inkSoft: const Color(0xFFB4B7BC),
    muted: const Color(0xFFA9ACB2),
    faint: const Color(0xFF8B8E94),
    boughtText: const Color(0xFFA0A3A8),
    lockedText: const Color(0xFF96999F),
    sendIdle: const Color(0x52ECEDEF),
    accent: const Color(0xFFE5A25E),
    cardBorder: const Color(0x29FFFFFF),
    border: const Color(0x1FFFFFFF),
    borderSoft: const Color(0x17FFFFFF),
    divider: const Color(0x14FFFFFF),
    pressed: const Color(0x12FFFFFF),
    focusBorder: const Color(0x66FFFFFF),
    toggleOff: const Color(0x33FFFFFF),
    toggleOn: const Color(0xFFECEDEF),
    knob: const Color(0xFF161618),
    scrim: const Color(0x80000000),
    dialogScrim: const Color(0x99000000),
    shade: const Color(0xFF000000),
    shadeFactor: 2.6,
  );

  static KitTokens of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  final Brightness brightness;

  final Color ground;
  final Color groupBed;
  final Color card;
  final Color raised;
  final Color panel;
  final Color soft;
  final Color chip;
  final Color track;
  final Color pressedRaised;

  final Color ink;
  final Color rowText;
  final Color inkBody;
  final Color inkSoft;
  final Color muted;
  final Color faint;
  final Color boughtText;
  final Color lockedText;
  final Color sendIdle;
  final Color accent;

  final Color cardBorder;
  final Color border;
  final Color borderSoft;
  final Color divider;
  final Color pressed;
  final Color focusBorder;
  final Color toggleOff;
  final Color toggleOn;
  final Color knob;
  final Color scrim;
  final Color dialogScrim;

  /// Shadow colour, and how much stronger shadows are than on a light page.
  final Color shade;
  final double shadeFactor;

  Color shadow(double alpha) =>
      shade.withValues(alpha: (alpha * shadeFactor).clamp(0, 1).toDouble());

  /// A shadow given by offset and CSS-like blur length.
  BoxShadow _drop(double y, double blur, double alpha) => BoxShadow(
    color: shadow(alpha),
    offset: Offset(0, y),
    // Flutter's radius to sigma rule is not the usual blur length.
    blurRadius: (blur / 2 - 0.5) / 0.57735,
  );

  List<BoxShadow> get cardShadow => [_drop(10, 24, 0.08)];
  List<BoxShadow> get cardFocusedShadow => [
    _drop(18, 40, 0.14),
    _drop(2, 6, 0.06),
  ];
  List<BoxShadow> get liftedShadow => [_drop(8, 20, 0.18), _drop(2, 7, 0.09)];
  List<BoxShadow> get floatShadow => [_drop(20, 48, 0.18), _drop(4, 12, 0.06)];
  List<BoxShadow> get fabShadow => [_drop(6, 18, 0.14), _drop(2, 5, 0.06)];
  List<BoxShadow> get valueShadow => [_drop(2, 6, 0.05), _drop(1, 2, 0.03)];
  List<BoxShadow> get quietShadow => [_drop(1, 3, 0.04)];
  List<BoxShadow> get plateShadow => [_drop(2, 6, 0.1), _drop(1, 2, 0.06)];
  List<BoxShadow> get segmentShadow => [_drop(3, 10, 0.1), _drop(1, 2, 0.05)];
  List<BoxShadow> get thumbShadow => [_drop(2, 6, 0.22)];
  List<BoxShadow> get toastShadow => [_drop(10, 26, 0.16), _drop(2, 6, 0.07)];
  List<BoxShadow> get noticeShadow => [_drop(12, 30, 0.18), _drop(2, 7, 0.08)];
  List<BoxShadow> get dialogShadow => [_drop(22, 52, 0.22), _drop(4, 12, 0.06)];
  List<BoxShadow> get confirmShadow => [_drop(4, 12, 0.1), _drop(1, 3, 0.05)];
  List<BoxShadow> get backShadow => [_drop(3, 10, 0.07), _drop(1, 2, 0.04)];
  List<BoxShadow> get templatesShadow => [
    _drop(6, 16, 0.09),
    _drop(1, 3, 0.05),
  ];

  /// What a title casts on a scrolled list; [above] runs 0..1.
  List<BoxShadow> headerShadow(double above) => [
    _drop(4, 12, 0.11 * above),
    _drop(1, 3, 0.06 * above),
  ];

  /// The platform font, not the bundled one of the older styles.
  TextStyle _text(
    double size,
    Color color, [
    FontWeight weight = FontWeight.w400,
    double height = 1.25,
    double spacing = 0,
  ]) => TextStyle(
    inherit: false,
    fontFamily: 'Roboto',
    textBaseline: TextBaseline.alphabetic,
    leadingDistribution: TextLeadingDistribution.even,
    decoration: TextDecoration.none,
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    letterSpacing: spacing,
  );

  TextStyle get cardTitle => _text(21, ink, FontWeight.w600);
  TextStyle get rowTitle => _text(17, rowText);

  /// A row name sized by [factor]: rows of the card at the back are drawn smaller.
  TextStyle rowTitleScaled(double factor) => _text(17 * factor, rowText);

  /// Perspective makes the right card's title look smaller than the left's.
  TextStyle get cardTitleFar => _text(22.3, ink, FontWeight.w600);

  TextStyle get amount => _text(14.5, muted);
  TextStyle get sign => _text(14, muted);
  TextStyle get heading => _text(16, ink, FontWeight.w500);
  TextStyle get headingName => _text(16, ink, FontWeight.w700);
  TextStyle get headingBody => _text(16, inkBody);
  TextStyle get headingAction => _text(14.5, inkSoft, FontWeight.w500);
  TextStyle get menuLabel => _text(12, ink, FontWeight.w500);
  TextStyle get panelTitle => _text(15.5, ink, FontWeight.w600);
  TextStyle get panelRow => _text(15, ink, FontWeight.w500);
  TextStyle get panelButton => _text(14.5, ink, FontWeight.w500);
  TextStyle get ghostButton => _text(13.5, inkSoft, FontWeight.w500);
  TextStyle get largeButton => _text(15.5, ink, FontWeight.w600);
  TextStyle get dialogButton => _text(15, inkSoft, FontWeight.w500);
  TextStyle get confirmButton => _text(15, ink, FontWeight.w600);
  TextStyle get valueTitle => _text(15.5, ink, FontWeight.w500);
  TextStyle get pillText => _text(13.5, ink, FontWeight.w500);
  TextStyle get fieldLabel => _text(12.5, muted, FontWeight.w500);
  TextStyle get fieldValue => _text(15.5, ink, FontWeight.w600);
  TextStyle get choice => _text(15.5, inkSoft, FontWeight.w500);
  TextStyle get segment => _text(14.5, inkSoft, FontWeight.w500);
  TextStyle get segmentChecked => _text(14.5, ink, FontWeight.w600);
  TextStyle get note => _text(12.5, muted);
  TextStyle get quietRow => _text(14, inkSoft, FontWeight.w500);
  TextStyle get dialogTitle => _text(18, ink, FontWeight.w600);
  TextStyle get body => _text(14.5, inkBody, FontWeight.w400, 1.45);
  TextStyle get input => _text(16, ink, FontWeight.w400, 1.3);
  TextStyle get error => _text(13, ink, FontWeight.w400, 1.35);
  TextStyle get pageTitle => _text(21, ink, FontWeight.w600, 1.25, -0.21);
  TextStyle get toast => _text(14.5, ink, FontWeight.w500);
  TextStyle get noticeAction => _text(14, ink, FontWeight.w600);
  TextStyle get noticeTitle => _text(16, ink, FontWeight.w600);
  TextStyle get noticeSubtitle => _text(15, inkBody);

  @override
  KitTokens copyWith({Color? accent}) => KitTokens(
    brightness: brightness,
    ground: ground,
    groupBed: groupBed,
    card: card,
    raised: raised,
    panel: panel,
    soft: soft,
    chip: chip,
    track: track,
    pressedRaised: pressedRaised,
    ink: ink,
    rowText: rowText,
    inkBody: inkBody,
    inkSoft: inkSoft,
    muted: muted,
    faint: faint,
    boughtText: boughtText,
    lockedText: lockedText,
    sendIdle: sendIdle,
    accent: accent ?? this.accent,
    cardBorder: cardBorder,
    border: border,
    borderSoft: borderSoft,
    divider: divider,
    pressed: pressed,
    focusBorder: focusBorder,
    toggleOff: toggleOff,
    toggleOn: toggleOn,
    knob: knob,
    scrim: scrim,
    dialogScrim: dialogScrim,
    shade: shade,
    shadeFactor: shadeFactor,
  );

  @override
  KitTokens lerp(KitTokens? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return KitTokens(
      brightness: t < 0.5 ? brightness : other.brightness,
      ground: mix(ground, other.ground),
      groupBed: mix(groupBed, other.groupBed),
      card: mix(card, other.card),
      raised: mix(raised, other.raised),
      panel: mix(panel, other.panel),
      soft: mix(soft, other.soft),
      chip: mix(chip, other.chip),
      track: mix(track, other.track),
      pressedRaised: mix(pressedRaised, other.pressedRaised),
      ink: mix(ink, other.ink),
      rowText: mix(rowText, other.rowText),
      inkBody: mix(inkBody, other.inkBody),
      inkSoft: mix(inkSoft, other.inkSoft),
      muted: mix(muted, other.muted),
      faint: mix(faint, other.faint),
      boughtText: mix(boughtText, other.boughtText),
      lockedText: mix(lockedText, other.lockedText),
      sendIdle: mix(sendIdle, other.sendIdle),
      accent: mix(accent, other.accent),
      cardBorder: mix(cardBorder, other.cardBorder),
      border: mix(border, other.border),
      borderSoft: mix(borderSoft, other.borderSoft),
      divider: mix(divider, other.divider),
      pressed: mix(pressed, other.pressed),
      focusBorder: mix(focusBorder, other.focusBorder),
      toggleOff: mix(toggleOff, other.toggleOff),
      toggleOn: mix(toggleOn, other.toggleOn),
      knob: mix(knob, other.knob),
      scrim: mix(scrim, other.scrim),
      dialogScrim: mix(dialogScrim, other.dialogScrim),
      shade: mix(shade, other.shade),
      shadeFactor: shadeFactor + (other.shadeFactor - shadeFactor) * t,
    );
  }
}

extension KitTokensContext on BuildContext {
  /// The kit colours; falls back to the brightness of the theme, so the parts also
  /// work under a theme that was not built by the app.
  KitTokens get kit {
    final theme = Theme.of(this);
    return theme.extension<KitTokens>() ?? KitTokens.of(theme.brightness);
  }
}
