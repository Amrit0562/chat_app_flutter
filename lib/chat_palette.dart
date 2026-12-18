import 'package:flutter/material.dart';

/// The colors of the web chat panel, in its light and dark themes.
class ChatPalette {
  const ChatPalette._({
    required this.dark,
    required this.background,
    required this.panel,
    required this.log,
    required this.text,
    required this.muted,
    required this.line,
    required this.mine,
    required this.mineText,
    required this.theirs,
    required this.input,
    required this.seen,
    required this.danger,
    required this.shadow,
    required this.statusBackground,
    required this.statusText,
  });

  static const light = ChatPalette._(
    dark: false,
    background: Color(0xFFFFFFFF),
    panel: Color(0xFFF0F2F5),
    log: Color(0xFFEFEAE2),
    text: Color(0xFF111B21),
    muted: Color(0xFF667781),
    line: Color(0xFFE9EDEF),
    mine: Color(0xFFD9FDD3),
    mineText: Color(0xFF111B21),
    theirs: Color(0xFFFFFFFF),
    input: Color(0xFFFFFFFF),
    seen: Color(0xFF027EB5),
    danger: Color(0xFFEA0038),
    shadow: Color(0x210B141A),
    statusBackground: Color(0xFFFDECEE),
    statusText: Color(0xFF9B1C2C),
  );

  static const darkTheme = ChatPalette._(
    dark: true,
    background: Color(0xFF111B21),
    panel: Color(0xFF202C33),
    log: Color(0xFF0B141A),
    text: Color(0xFFE9EDEF),
    muted: Color(0xFF8696A0),
    line: Color(0xFF2A3942),
    mine: Color(0xFF005C4B),
    mineText: Color(0xFFE9EDEF),
    theirs: Color(0xFF202C33),
    input: Color(0xFF2A3942),
    seen: Color(0xFF53BDEB),
    danger: Color(0xFFF15C6D),
    shadow: Color(0x4D000000),
    statusBackground: Color(0xFF4A1D24),
    statusText: Color(0xFFFFD6DC),
  );

  static ChatPalette of(bool dark) => dark ? darkTheme : light;

  static const accent = Color(0xFF00A884);

  final bool dark;
  final Color background;
  final Color panel;
  final Color log;
  final Color text;
  final Color muted;
  final Color line;
  final Color mine;
  final Color mineText;
  final Color theirs;
  final Color input;
  final Color seen;
  final Color danger;
  final Color shadow;
  final Color statusBackground;
  final Color statusText;

  /// A faint wash of the text color, used behind quotes and file cards.
  Color get wash => text.withValues(alpha: 0.06);

  Color get avatar => Color.alphaBlend(accent.withValues(alpha: 0.2), background);

  List<BoxShadow> get bubbleShadow => [
    BoxShadow(color: shadow, offset: const Offset(0, 1), blurRadius: 0.5),
  ];
}
