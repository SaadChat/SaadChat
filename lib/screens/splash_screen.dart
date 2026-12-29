import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/saadchat_logo.dart';

/// Shown while Firebase starts and while we find out if you are logged in.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.error, this.onRetry});

  final String? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.dark,
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [AppColors.primary, AppColors.dark],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SaadChatLogo(size: 120),
                const SizedBox(height: 24),
                const Text(
                  'SaadChat',
                  style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text('Chat with the people you love', style: TextStyle(color: Colors.white70)),
                const SizedBox(height: 40),
                if (error == null)
                  const CircularProgressIndicator(color: Colors.white)
                else ...[
                  const Icon(Icons.error_outline, color: Colors.white, size: 36),
                  const SizedBox(height: 12),
                  Text(
                    'Could not start the app.\n$error\n\nCheck that google-services.json is in android/app/.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 16),
                  if (onRetry != null)
                    ElevatedButton(
                      onPressed: onRetry,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.primary,
                        minimumSize: const Size(160, 48),
                      ),
                      child: const Text('Try again'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
