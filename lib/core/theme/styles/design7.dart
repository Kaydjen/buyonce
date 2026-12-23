import 'package:flutter/material.dart';

import '../app_tokens.dart';

/// Design 7, the app's look: soft raised shapes (white and #0D2750-at-18% shadows).
/// Accent: apricot. The dark variant is neutral grey, like a dark soft tile, with a thin
/// rim on the cards.
abstract final class Design7 {
  static const dark = AppTokens(
    brightness: Brightness.dark,
    background: Color(0xFF161618),
    surface: Color(0xFF161618),
    tint: Color(0xFF141416),
    line: Color(0xFF0F0F11),
    text: Color(0xFFECEDEF),
    muted: Color(0xFFA0A3A8),
    accent: Color(0xFFE5A25E),
    needMark: Color(0xFFE5A25E),
    radiusField: 999,
    radiusCard: 28,
    radiusButton: 999,
    gutter: 24,
    inset: 6,
    depth: 10,
    accentAsText: false,
    shadowLight: Color(0xFF2C2D31),
    shadowLightScale: 0,
    rim: Color(0x33FFFFFF),
    sheen: Color(0xFF1B1B1E),
    shadowDark: Color(0xFF050506),
    headingSize: 20,
    displayOnControls: true,
    fontFamily: 'Montserrat',
    titleWeight: FontWeight.w600,
    bodyWeight: FontWeight.w400,
    titleSpacing: 0,
    bodySpacing: 0,
    captionSpacing: 1.2,
    capsTitles: true,
  );

  static const light = AppTokens(
    brightness: Brightness.light,
    background: Color(0xFFE5EAF0),
    surface: Color(0xFFE5EAF0),
    tint: Color(0xFFD7DEE7),
    line: Color(0x1F0D2750),
    text: Color(0xFF1F2733),
    muted: Color(0xFF565F70),
    accent: Color(0xFFF7993E),
    needMark: Color(0xFFF1B684),
    radiusField: 999,
    radiusCard: 28,
    radiusButton: 999,
    gutter: 24,
    inset: 6,
    depth: 11,
    shadowBlur: 1.5,
    accentAsText: false,
    shadowLight: Color(0xFFFFFFFF),
    shadowDark: Color(0x470D2750),
    headingSize: 20,
    displayOnControls: true,
    fontFamily: 'Montserrat',
    titleWeight: FontWeight.w600,
    bodyWeight: FontWeight.w400,
    titleSpacing: 0,
    bodySpacing: 0,
    captionSpacing: 1.2,
    capsTitles: true,
  );
}
