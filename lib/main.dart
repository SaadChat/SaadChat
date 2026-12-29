import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timeago/timeago.dart' as timeago;

import 'config/app_config.dart';
import 'providers/providers.dart';
import 'router/app_router.dart';
import 'screens/splash_screen.dart';
import 'services/notification_service.dart';
import 'theme/app_theme.dart';
import 'utils/helpers.dart';
import 'widgets/app_lifecycle_handler.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SaadChatBootstrap());
}

/// Shows the splash screen while Firebase starts, then runs the real app.
class SaadChatBootstrap extends StatefulWidget {
  const SaadChatBootstrap({super.key});

  @override
  State<SaadChatBootstrap> createState() => _SaadChatBootstrapState();
}

class _SaadChatBootstrapState extends State<SaadChatBootstrap> {
  ProviderContainer? _container;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    if (_error != null) setState(() => _error = null);
    try {
      final minSplash = Future<void>.delayed(const Duration(milliseconds: 1200));

      // Firebase reads its settings from android/app/google-services.json
      await Firebase.initializeApp();

      // App Check: proves to Firebase that requests come from the real SaadChat app.
      // It never stops the app from starting (errors are only logged).
      if (AppConfig.appCheckEnabled) {
        try {
          await FirebaseAppCheck.instance.activate(
            providerAndroid: kDebugMode ? const AndroidDebugProvider() : const AndroidPlayIntegrityProvider(),
          );
        } catch (e) {
          debugPrint('App Check could not start: $e');
        }
      }
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      final prefs = await SharedPreferences.getInstance();
      await NotificationService.instance.init();
      timeago.setLocaleMessages('en_short', timeago.EnShortMessages());

      await minSplash;

      final container = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      );
      // Tapping a notification opens that chat.
      NotificationService.instance.onOpenChat = (payload) {
        final route = routeForPayload(payload);
        if (route != null) container.read(routerProvider).push(route);
      };

      if (!mounted) return;
      setState(() => _container = container);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final container = _container;
    if (container == null) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: SplashScreen(error: _error, onRetry: _init),
      );
    }
    return UncontrolledProviderScope(
      container: container,
      child: const SaadChatApp(),
    );
  }
}

class SaadChatApp extends ConsumerWidget {
  const SaadChatApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'SaadChat',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeModeProvider),
      routerConfig: router,
      builder: (context, child) => AppLifecycleHandler(child: child ?? const SizedBox.shrink()),
    );
  }
}
