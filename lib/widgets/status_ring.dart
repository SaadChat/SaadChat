import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'user_avatar.dart';

/// A profile picture with a ring around it: one arc per status.
/// Green arcs = not seen yet, grey arcs = already seen.
class StatusRingAvatar extends StatelessWidget {
  const StatusRingAvatar({
    super.key,
    required this.name,
    required this.photoUrl,
    required this.total,
    required this.unseen,
    this.radius = 28,
    this.showAdd = false,
  });

  final String name;
  final String photoUrl;

  /// Number of statuses (0 = no ring).
  final int total;

  /// How many of them are not seen yet (the newest ones).
  final int unseen;
  final double radius;

  /// A small + badge (for "My status").
  final bool showAdd;

  @override
  Widget build(BuildContext context) {
    final gap = total > 0 ? 5.0 : 0.0;
    final size = (radius + gap + 2) * 2;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (total > 0)
            CustomPaint(
              size: Size(size, size),
              painter: _RingPainter(
                total: total,
                unseen: unseen,
                seenColor: AppColors.isDark(context) ? const Color(0xFF55646D) : const Color(0xFFB8C0C6),
              ),
            ),
          UserAvatar(name: name, photoUrl: photoUrl, radius: radius),
          if (showAdd)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: radius * 0.8,
                height: radius * 0.8,
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.surface(context), width: 2),
                ),
                child: Icon(Icons.add, color: Colors.white, size: radius * 0.55),
              ),
            ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.total, required this.unseen, required this.seenColor});

  final int total;
  final int unseen;
  final Color seenColor;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(1.5, 1.5, size.width - 3, size.height - 3);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final gap = total > 1 ? 0.22 : 0.0;
    final sweep = (2 * math.pi - gap * total) / total;
    for (var i = 0; i < total; i++) {
      // The oldest statuses come first (they are the "seen" ones).
      final isUnseen = i >= total - unseen;
      paint.color = isUnseen ? AppColors.accent : seenColor;
      final start = -math.pi / 2 + i * (sweep + gap) + gap / 2;
      canvas.drawArc(rect, start, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.total != total || old.unseen != unseen || old.seenColor != seenColor;
}
