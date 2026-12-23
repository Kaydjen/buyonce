import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Every colour, radius and spacing value the screens use. Screens read it through
/// `context.tokens`; the values live in `styles/`, the mapping to `ThemeData` in
/// `app_theme.dart`.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.tint,
    required this.line,
    required this.text,
    required this.muted,
    required this.accent,
    required this.needMark,
    this.radiusField = 12,
    this.radiusCard = 14,
    this.inset = 0,
    this.radiusButton = 999,
    this.gutter = 16,
    this.lineWidth = 1,
    this.displayOnControls = true,
    this.depth = 0,
    this.shadowBlur = 1.8,
    this.accentAsText = true,
    this.shadowLight,
    this.shadowDark,
    this.shadowLightScale = 1,
    this.rim,
    this.sheen,
    this.accentInk,
    this.headingSize = 22,
    this.captionSpacing,
    this.fontFamily,
    this.titleWeight = FontWeight.w500,
    this.bodyWeight = FontWeight.w400,
    this.titleSpacing = 0,
    this.bodySpacing = 0,
    this.capsTitles = false,
  });

  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color tint;
  final Color line;
  final Color text;

  /// Secondary text; at least 4.5:1 on [tint], so taken rows stay readable.
  final Color muted;

  /// The single accent: the Send button (checks carry no accent).
  final Color accent;

  /// The mark of a needed product in Plan.
  final Color needMark;

  final double radiusField;

  final double radiusCard;

  final double inset;

  final double radiusButton;

  /// Side padding of screens.
  final double gutter;

  /// Thickness of dividers and outlines.
  final double lineWidth;

  /// Buttons, tabs and small labels use [displayFamily]; otherwise [fontFamily].
  final bool displayOnControls;

  /// Soft-UI depth: the offset of the raised shadows (the blur is 1.8 times that); 0 = flat.
  final double depth;

  /// Blur of a raised shadow as a multiple of its offset.
  final double shadowBlur;

  /// The accent may colour text. Off: text stays neutral and the accent shows only as a
  /// small dot (an orange text on a light page is muddy or too faint).
  final bool accentAsText;

  final Color? shadowLight;
  final Color? shadowDark;

  /// The light shadow is this part of the dark one in size: on a dark page a full-size
  /// light shadow turns into a grey fog around the cards.
  final double shadowLightScale;

  /// A thin light line along the top edge of cards, gone before the middle of the sides
  /// (the edge a raised plate catches light on); null = none.
  final Color? rim;

  /// The top colour of a card's vertical gradient into [surface]: a faint convexity
  /// without a second shadow; null = a flat card.
  final Color? sheen;

  /// The accent where it is text or a thin line on a surface (needs 4.5:1); the accent
  /// itself when null. Fills and bars use [accent].
  final Color? accentInk;
  Color get ink => accentInk ?? accent;

  /// Font size of the heading in the top bar and of app bar titles.
  final double headingSize;

  /// Letter spacing of card titles; the title spacing when null.
  final double? captionSpacing;

  /// The two soft shadows of a raised shape (light from the top left); none when flat.
  List<BoxShadow> raised([double scale = 1]) {
    final light = shadowLight;
    final dark = shadowDark;
    if (depth == 0 || light == null || dark == null) return const [];
    final d = depth * scale;
    final l = d * shadowLightScale;
    return [
      if (shadowLightScale > 0)
        BoxShadow(
          color: light,
          offset: Offset(-l, -l),
          blurRadius: shadowBlur * l,
        ),
      BoxShadow(color: dark, offset: Offset(d, d), blurRadius: shadowBlur * d),
    ];
  }

  /// [style] of a control (tab, button label) in the family the style wants there.
  TextStyle controlStyle(TextStyle style) =>
      displayOnControls || fontFamily == null
      ? style
      : style.copyWith(fontFamily: fontFamily, letterSpacing: bodySpacing);

  /// Bundled variable font (weight axis); null = the platform font.
  final String? fontFamily;

  final FontWeight titleWeight;
  final FontWeight bodyWeight;
  final double titleSpacing;
  final double bodySpacing;

  /// Card titles are upper case.
  final bool capsTitles;

  /// [style] in weight [w]; with the bundled font the weight axis is set too.
  TextStyle weighted(TextStyle style, FontWeight w) => style.copyWith(
    fontWeight: w,
    fontVariations: fontFamily == null
        ? null
        : [FontVariation('wght', w.value.toDouble())],
  );

  @override
  AppTokens copyWith({
    Brightness? brightness,
    Color? background,
    Color? surface,
    Color? tint,
    Color? line,
    Color? text,
    Color? muted,
    Color? accent,
    Color? needMark,
    double? radiusField,
    double? radiusCard,
    double? inset,
    double? radiusButton,
    double? gutter,
    double? lineWidth,
    bool? displayOnControls,
    double? depth,
    double? shadowBlur,
    bool? accentAsText,
    Color? shadowLight,
    Color? shadowDark,
    double? shadowLightScale,
    Color? rim,
    Color? sheen,
    Color? accentInk,
    double? headingSize,
    double? captionSpacing,
    String? fontFamily,
    FontWeight? titleWeight,
    FontWeight? bodyWeight,
    double? titleSpacing,
    double? bodySpacing,
    bool? capsTitles,
  }) => AppTokens(
    brightness: brightness ?? this.brightness,
    background: background ?? this.background,
    surface: surface ?? this.surface,
    tint: tint ?? this.tint,
    line: line ?? this.line,
    text: text ?? this.text,
    muted: muted ?? this.muted,
    accent: accent ?? this.accent,
    needMark: needMark ?? this.needMark,
    radiusField: radiusField ?? this.radiusField,
    radiusCard: radiusCard ?? this.radiusCard,
    inset: inset ?? this.inset,
    radiusButton: radiusButton ?? this.radiusButton,
    gutter: gutter ?? this.gutter,
    lineWidth: lineWidth ?? this.lineWidth,
    displayOnControls: displayOnControls ?? this.displayOnControls,
    depth: depth ?? this.depth,
    shadowBlur: shadowBlur ?? this.shadowBlur,
    accentAsText: accentAsText ?? this.accentAsText,
    shadowLight: shadowLight ?? this.shadowLight,
    shadowDark: shadowDark ?? this.shadowDark,
    shadowLightScale: shadowLightScale ?? this.shadowLightScale,
    rim: rim ?? this.rim,
    sheen: sheen ?? this.sheen,
    accentInk: accentInk ?? this.accentInk,
    headingSize: headingSize ?? this.headingSize,
    captionSpacing: captionSpacing ?? this.captionSpacing,
    fontFamily: fontFamily ?? this.fontFamily,
    titleWeight: titleWeight ?? this.titleWeight,
    bodyWeight: bodyWeight ?? this.bodyWeight,
    titleSpacing: titleSpacing ?? this.titleSpacing,
    bodySpacing: bodySpacing ?? this.bodySpacing,
    capsTitles: capsTitles ?? this.capsTitles,
  );

  @override
  AppTokens lerp(AppTokens? other, double t) {
    if (other == null) return this;
    return AppTokens(
      brightness: t < 0.5 ? brightness : other.brightness,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      tint: Color.lerp(tint, other.tint, t)!,
      line: Color.lerp(line, other.line, t)!,
      text: Color.lerp(text, other.text, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      needMark: Color.lerp(needMark, other.needMark, t)!,
      radiusField: lerpDouble(radiusField, other.radiusField, t)!,
      radiusCard: lerpDouble(radiusCard, other.radiusCard, t)!,
      inset: lerpDouble(inset, other.inset, t)!,
      radiusButton: lerpDouble(radiusButton, other.radiusButton, t)!,
      gutter: lerpDouble(gutter, other.gutter, t)!,
      lineWidth: lerpDouble(lineWidth, other.lineWidth, t)!,
      displayOnControls: t < 0.5 ? displayOnControls : other.displayOnControls,
      depth: lerpDouble(depth, other.depth, t)!,
      shadowBlur: lerpDouble(shadowBlur, other.shadowBlur, t)!,
      accentAsText: t < 0.5 ? accentAsText : other.accentAsText,
      shadowLight: Color.lerp(shadowLight, other.shadowLight, t),
      shadowDark: Color.lerp(shadowDark, other.shadowDark, t),
      shadowLightScale: lerpDouble(
        shadowLightScale,
        other.shadowLightScale,
        t,
      )!,
      rim: Color.lerp(rim, other.rim, t),
      sheen: Color.lerp(sheen, other.sheen, t),
      accentInk: Color.lerp(accentInk, other.accentInk, t),
      headingSize: lerpDouble(headingSize, other.headingSize, t)!,
      captionSpacing: lerpDouble(captionSpacing, other.captionSpacing, t),
      fontFamily: t < 0.5 ? fontFamily : other.fontFamily,
      titleWeight: FontWeight.lerp(titleWeight, other.titleWeight, t)!,
      bodyWeight: FontWeight.lerp(bodyWeight, other.bodyWeight, t)!,
      titleSpacing: lerpDouble(titleSpacing, other.titleSpacing, t)!,
      bodySpacing: lerpDouble(bodySpacing, other.bodySpacing, t)!,
      capsTitles: t < 0.5 ? capsTitles : other.capsTitles,
    );
  }
}

extension AppTokensContext on BuildContext {
  AppTokens get tokens => Theme.of(this).extension<AppTokens>()!;
}
