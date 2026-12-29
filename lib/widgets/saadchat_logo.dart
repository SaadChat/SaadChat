import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Our own logo: a green round badge with a chat bubble and the letter S.
class SaadChatLogo extends StatelessWidget {
  const SaadChatLogo({super.key, this.size = 96});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [AppColors.accent, AppColors.primary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(Icons.chat_bubble_rounded, color: Colors.white, size: size * 0.6),
          Padding(
            padding: EdgeInsets.only(bottom: size * 0.05),
            child: Text(
              'S',
              style: TextStyle(
                color: AppColors.primary,
                fontSize: size * 0.27,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
