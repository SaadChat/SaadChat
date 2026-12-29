import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The chat background: a soft colour with a faint pattern of little icons
/// (our own design). Painted once and cached, so scrolling stays smooth.
class ChatWallpaper extends StatelessWidget {
  const ChatWallpaper({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.isDark(context);
    return Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(painter: _DoodlePainter(dark: dark)),
          ),
        ),
        child,
      ],
    );
  }
}

class _DoodlePainter extends CustomPainter {
  _DoodlePainter({required this.dark});

  final bool dark;

  static const List<IconData> _icons = [
    Icons.chat_bubble_outline,
    Icons.favorite_border,
    Icons.star_border,
    Icons.music_note_outlined,
    Icons.emoji_emotions_outlined,
    Icons.call_outlined,
    Icons.photo_camera_outlined,
    Icons.local_florist_outlined,
    Icons.coffee_outlined,
    Icons.wb_sunny_outlined,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = dark ? const Color(0xFF0B141A) : const Color(0xFFEFEAE2),
    );

    final color = dark ? const Color(0x14FFFFFF) : const Color(0x1A5B4A3A);
    final painters = _icons.map((icon) {
      final painter = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: 24, color: color),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      return painter;
    }).toList();

    const step = 74.0;
    var row = 0;
    for (var y = 20.0; y < size.height + step; y += step, row++) {
      var col = 0;
      for (var x = (row.isOdd ? step / 2 : 0.0) + 14; x < size.width + step; x += step, col++) {
        final painter = painters[(row * 3 + col * 7) % painters.length];
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(((row + col) % 5 - 2) * 0.22);
        painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DoodlePainter oldDelegate) => oldDelegate.dark != dark;
}
