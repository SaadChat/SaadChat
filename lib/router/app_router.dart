import 'dart:typed_data';

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/call_model.dart';
import '../models/login_request.dart';
import '../models/message_model.dart';
import '../providers/providers.dart';
import '../screens/add_contact_screen.dart';
import '../screens/archived_chats_screen.dart';
import '../screens/call_screen.dart';
import '../screens/chat_screen.dart';
import '../screens/contacts_screen.dart';
import '../screens/create_group_screen.dart';
import '../screens/email_code_screen.dart';
import '../screens/forward_screen.dart';
import '../screens/group_info_screen.dart';
import '../screens/group_permissions_screen.dart';
import '../screens/home_screen.dart';
import '../screens/image_viewer_screen.dart';
import '../screens/incoming_call_screen.dart';
import '../screens/login_request_screen.dart';
import '../e2ee/e2ee_widgets.dart';
import '../e2ee/safety_number_screen.dart';
import '../screens/join_group_screen.dart';
import '../screens/location_screen.dart';
import '../screens/notification_help_screen.dart';
import '../screens/privacy_screen.dart';
import '../screens/starred_screen.dart';
import '../screens/login_screen.dart';
import '../screens/profile_form_screen.dart';
import '../screens/profile_screen.dart';
import '../screens/select_members_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/splash_screen.dart';
import '../screens/status_compose_screen.dart';
import '../screens/video_player_screen.dart';
import '../screens/view_once_image_screen.dart';
import '../screens/status_viewer_screen.dart';

const Set<String> _authRoutes = {'/login', '/email-code'};

/// All screens of the app and the rules for which screen to show.
final routerProvider = Provider<GoRouter>((ref) {
  // When the login state changes, tell go_router to run "redirect" again.
  final refresh = ValueNotifier<int>(0);
  ref.listen<SessionState>(sessionProvider, (previous, next) {
    refresh.value++;
  });
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) {
      final session = ref.read(sessionProvider);
      final location = state.matchedLocation;

      // Invite links: saadchat://join/CODE (or just /CODE) open the join screen.
      final uri = state.uri;
      if (uri.scheme == 'saadchat' && uri.host == 'join' && uri.pathSegments.isNotEmpty) {
        return '/join/${uri.pathSegments.first}';
      }
      final shortCode = RegExp(r'^/([A-Z2-9]{10})$').firstMatch(uri.path);
      if (shortCode != null) return '/join/${shortCode.group(1)}';

      switch (session) {
        case SessionState.loading:
          return location == '/splash' ? null : '/splash';
        case SessionState.loggedOut:
          return _authRoutes.contains(location) ? null : '/login';
        case SessionState.needsProfile:
          return location == '/profile-setup' ? null : '/profile-setup';
        case SessionState.ready:
          if (location == '/splash' || location == '/profile-setup' || _authRoutes.contains(location)) {
            return '/chats';
          }
          return null;
      }
    },
    routes: [
      GoRoute(path: '/splash', builder: (context, state) => const SplashScreen()),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/email-code',
        builder: (context, state) {
          final args = state.extra;
          if (args is! EmailCodeArgs) return const LoginScreen();
          return EmailCodeScreen(args: args);
        },
      ),
      GoRoute(
        path: '/login-request',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is! LoginRequest) return const HomeScreen();
          return LoginRequestScreen(request: extra);
        },
      ),
      GoRoute(path: '/profile-setup', builder: (context, state) => const ProfileFormScreen(isSetup: true)),
      // Home: three tabs (Chats | Status | Calls)
      GoRoute(path: '/chats', builder: (context, state) => const HomeScreen()),
      GoRoute(path: '/settings', builder: (context, state) => const SettingsScreen()),
      GoRoute(
        path: '/status-view',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is! StatusViewArgs) return const HomeScreen();
          return StatusViewerScreen(args: extra);
        },
      ),
      GoRoute(
        path: '/status-compose',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is StatusComposeArgs) {
            return StatusComposeScreen(
              photo: extra.isVideo ? null : extra.file,
              video: extra.isVideo ? extra.file : null,
            );
          }
          return StatusComposeScreen(photo: extra is File ? extra : null);
        },
      ),
      GoRoute(path: '/contacts', builder: (context, state) => const ContactsScreen()),
      GoRoute(
        path: '/chat/:chatId',
        builder: (context, state) => ChatScreen(chatId: state.pathParameters['chatId']!),
      ),
      GoRoute(path: '/edit-profile', builder: (context, state) => const ProfileFormScreen(isSetup: false)),
      GoRoute(
        path: '/profile/:uid',
        builder: (context, state) => ProfileScreen(uid: state.pathParameters['uid']!),
      ),
      GoRoute(
        path: '/forward',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is! MessageModel) return const HomeScreen();
          return ForwardScreen(message: extra);
        },
      ),
      GoRoute(
        path: '/safety',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is! SafetyArgs) return const HomeScreen();
          return SafetyNumberScreen(args: extra);
        },
      ),
      GoRoute(
        path: '/e2ee-image',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is! E2eeImageArgs) return const HomeScreen();
          return E2eeImageScreen(args: extra);
        },
      ),
      GoRoute(
        path: '/location',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is! LocationArgs) return const HomeScreen();
          return LocationScreen(args: extra);
        },
      ),
      GoRoute(path: '/starred', builder: (context, state) => const StarredScreen()),
      GoRoute(path: '/privacy', builder: (context, state) => const PrivacyScreen()),
      GoRoute(path: '/notification-help', builder: (context, state) => const NotificationHelpScreen()),
      GoRoute(path: '/join', builder: (context, state) => const JoinGroupScreen()),
      GoRoute(
        path: '/join/:code',
        builder: (context, state) => JoinGroupScreen(code: state.pathParameters['code'] ?? ''),
      ),
      GoRoute(path: '/archived', builder: (context, state) => const ArchivedChatsScreen()),
      GoRoute(path: '/add-contact', builder: (context, state) => const AddContactScreen()),
      GoRoute(path: '/new-group', builder: (context, state) => const CreateGroupScreen()),
      GoRoute(
        path: '/select-members',
        builder: (context, state) {
          final extra = state.extra;
          return SelectMembersScreen(args: extra is SelectMembersArgs ? extra : const SelectMembersArgs());
        },
      ),
      GoRoute(
        path: '/group/:groupId',
        builder: (context, state) => ChatScreen(chatId: state.pathParameters['groupId']!, isGroup: true),
        routes: [
          GoRoute(
            path: 'info',
            builder: (context, state) => GroupInfoScreen(groupId: state.pathParameters['groupId']!),
          ),
          GoRoute(
            path: 'permissions',
            builder: (context, state) => GroupPermissionsScreen(groupId: state.pathParameters['groupId']!),
          ),
        ],
      ),
      GoRoute(
        path: '/call',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is! CallArgs) return const SplashScreen();
          return CallScreen(args: extra);
        },
      ),
      GoRoute(
        path: '/incoming-call',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is! CallModel) return const SplashScreen();
          return IncomingCallScreen(call: extra);
        },
      ),
      GoRoute(
        path: '/video',
        builder: (context, state) {
          final extra = state.extra;
          return VideoPlayerScreen(args: extra is VideoPlayerArgs ? extra : const VideoPlayerArgs(url: ''));
        },
      ),
      GoRoute(
        path: '/view-once',
        builder: (context, state) {
          final extra = state.extra;
          if (extra is Uint8List) return ViewOnceImageScreen(bytes: extra);
          return ViewOnceImageScreen(url: extra is String ? extra : '');
        },
      ),
      GoRoute(
        path: '/image',
        builder: (context, state) => ImageViewerScreen(url: (state.extra as String?) ?? ''),
      ),
    ],
  );
});
