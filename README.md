# SaadChat

A WhatsApp-style chat app built with Flutter, Firebase, Supabase and Agora.

**Created by Saad.**

## Features

- Login with Gmail + 6-digit email code, or Google sign-in. One device per account.
- Text, photo, video, voice messages and documents of any type (up to 50 MB).
- Location and live location, reply, forward, edit, emoji reactions,
  delete for me / for everyone, star messages.
- View-once photo / video / voice with screenshot and recording block.
- Link preview cards, typing indicator, sent / delivered / read ticks.
- Disappearing messages (24 hours / 7 days / 90 days).
- Groups with admins, permissions, invite links, up to 256 members,
  group voice/video calls up to 8 people.
- 1-to-1 voice and video calls (Agora), call logs, missed-call notification.
- Status (text, photo, video) for 24 hours.
- Privacy controls: hide last seen / photo, read receipts off, block / report,
  archive, block screenshots, sign out of all devices, delete account.
- End-to-end encryption with the Signal Protocol (`libsignal`) for 1-to-1
  and group chats. Keys stay in the Android Keystore.

Honest limits: status posts are not end-to-end encrypted, there is no chat
backup/restore, and a fresh login creates new encryption keys, so old
encrypted messages cannot be read on a new phone. See
`docs/SECURITY_NOTES.md`.

## Setup (your own backend)

You need your own Firebase, Supabase and Agora projects. No real keys are
in this repository.

1. **Config files** - copy each example and fill in your own values:
   - `lib/config/app_keys.example.dart` -> `lib/config/app_keys.dart`
     (your Agora App ID)
   - `lib/config/storage_config.example.dart` -> `lib/config/storage_config.dart`
     (your Supabase URL and anon key)
   - `lib/config/auth_config.example.dart` -> `lib/config/auth_config.dart`
     (your Google Web client ID)
   These three files are git-ignored. Never commit them.
2. **Firebase** - create a project, add an Android app
   (`com.saad.saadchat` or your own package name), download
   `google-services.json` into `android/app/` (git-ignored), enable
   Authentication (Google + custom token), create Firestore and publish
   `firebase/firestore.rules`.
3. **Supabase** - create a project, make a public storage bucket
   `chat-images` (50 MB), run the SQL files in `supabase/migrations/`
   in order, deploy the Edge Functions in `supabase/functions/`
   (`email-otp`, `send-push`, `agora-token`, `join-group`,
   `delete-account`), and set the secrets listed in `supabase/.env.example`
   as Supabase secrets (never in code).
4. **Agora** - create a project, put the App ID in `app_keys.dart` and the
   App ID + App Certificate in the Supabase secrets for the token function.
5. **Build**:
   ```
   flutter pub get
   flutter analyze
   flutter run
   ```
   Android minSdk is 24. For a release build, create your own keystore
   first, then:
   ```
   flutter build apk --release --obfuscate --split-debug-info=build/symbols
   ```

## Credit

SaadChat was created by **Saad**.
