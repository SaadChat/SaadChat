import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Round profile picture. Without a photo it shows a coloured circle with the
/// first letter of the name (every name gets its own colour).
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.name, this.photoUrl = '', this.radius = 24});

  final String name;
  final String photoUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? '?' : name.trim().substring(0, 1).toUpperCase();
    if (photoUrl.isEmpty) {
      final base = AppColors.forName(name);
      return Container(
        width: radius * 2,
        height: radius * 2,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: [base, Color.lerp(base, Colors.black, 0.28) ?? base],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Text(
          letter,
          style: TextStyle(color: Colors.white, fontSize: radius * 0.95, fontWeight: FontWeight.w700),
        ),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.divider(context),
      backgroundImage: CachedNetworkImageProvider(photoUrl),
    );
  }
}
