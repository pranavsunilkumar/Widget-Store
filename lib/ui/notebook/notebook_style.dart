import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/notebook.dart';

/// Colors and type for one [NotebookTheme]. The accent is always the
/// notebook's own color, so it is not part of the palette.
class NotebookPalette {
  const NotebookPalette({
    required this.surface,
    required this.onSurface,
    required this.muted,
    required this.card,
    required this.ink,
    required this.dark,
    this.fontFamily,
  });

  final Color surface;
  final Color onSurface;
  final Color muted;
  final Color card;

  /// Color of texture lines and dots on [surface].
  final Color ink;
  final bool dark;

  /// A system font family. Not bundled, so it falls back to the default font
  /// on a device that lacks it.
  final String? fontFamily;

  static NotebookPalette of(NotebookTheme theme) => switch (theme) {
        NotebookTheme.cleanLight => const NotebookPalette(
            surface: Color(0xFFFFFFFF),
            onSurface: Color(0xFF1B1B1F),
            muted: Color(0xFF5F6368),
            card: Color(0xFFF3F4F6),
            ink: Color(0xFFC3CAD5),
            dark: false,
          ),
        NotebookTheme.editorial => const NotebookPalette(
            surface: Color(0xFFFAF8F3),
            onSurface: Color(0xFF1F1A17),
            muted: Color(0xFF6B625A),
            card: Color(0xFFFFFFFF),
            ink: Color(0xFFD9D2C6),
            dark: false,
            fontFamily: 'serif',
          ),
        NotebookTheme.tactical => const NotebookPalette(
            surface: Color(0xFF0E1512),
            onSurface: Color(0xFFD7F5E3),
            muted: Color(0xFF7FA38F),
            card: Color(0xFF16211C),
            ink: Color(0xFF2B433B),
            dark: true,
            fontFamily: 'monospace',
          ),
        NotebookTheme.warmPaper => const NotebookPalette(
            surface: Color(0xFFF6EDDC),
            onSurface: Color(0xFF3B2F22),
            muted: Color(0xFF85735C),
            card: Color(0xFFFBF5E8),
            ink: Color(0xFFD2BE98),
            dark: false,
          ),
      };

  TextStyle style(TextStyle? base, {Color? color}) =>
      (base ?? const TextStyle()).copyWith(color: color ?? onSurface, fontFamily: fontFamily);
}

/// Draws a notebook texture. Cheap enough for a page background; wrap a
/// scrolling page in a RepaintBoundary.
class TexturePainter extends CustomPainter {
  const TexturePainter(this.texture, this.ink);

  final NotebookTexture texture;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    switch (texture) {
      case NotebookTexture.plain:
        return;
      case NotebookTexture.ruled:
        final p = Paint()
          ..color = ink
          ..strokeWidth = 1;
        for (var y = 30.0; y < size.height; y += 28) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
        }
      case NotebookTexture.dotGrid:
        final p = Paint()..color = ink;
        for (var y = 16.0; y < size.height; y += 20) {
          for (var x = 16.0; x < size.width; x += 20) {
            canvas.drawCircle(Offset(x, y), 1.2, p);
          }
        }
      case NotebookTexture.grain:
        // Fixed seed so the grain does not shimmer between repaints.
        final rnd = math.Random(7);
        final count = (size.width * size.height / 90).clamp(0, 2500).toInt();
        final p = Paint();
        for (var i = 0; i < count; i++) {
          p.color = ink.withValues(alpha: 0.25 + rnd.nextDouble() * 0.5);
          canvas.drawCircle(
            Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height),
            0.4 + rnd.nextDouble() * 0.6,
            p,
          );
        }
    }
  }

  @override
  bool shouldRepaint(TexturePainter old) => old.texture != texture || old.ink != ink;
}
