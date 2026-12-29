# SaadChat

[![GitHub stars](https://img.shields.io/github/stars/SaadChat/SaadChat?style=social)](https://github.com/SaadChat/SaadChat/stargazers)
[![GitHub forks](https://img.shields.io/github/forks/SaadChat/SaadChat?style=social)](https://github.com/SaadChat/SaadChat/network/members)
[![Latest release](https://img.shields.io/github/v/release/SaadChat/SaadChat)](https://github.com/SaadChat/SaadChat/releases)

A full WhatsApp-style chat app built with Flutter, Firebase, Supabase and Agora.
Not just a UI clone — the complete working system is here: login, real-time
messaging, media, calls, groups, status, privacy controls and end-to-end
encryption, all wired to a real backend.

**Created by Saad** — a 10th class Computer Science student from Pakistan who
has been building games and apps since 2019.

## Why this project is useful for developers

If you want to build your own chat app, this repository shows the whole
picture in one place:

- **Real-time messaging** with sent / delivered / read ticks, typing
  indicators, replies, reactions, edits and disappearing messages
- **Media pipeline** — photos, videos, voice notes and documents up to 50 MB,
  plus view-once media with screenshot and recording block
- **Voice and video calls** with Agora, including group calls and call logs
- **Groups** with admins, permissions and invite links
- **End-to-end encryption** with the Signal Protocol for 1-to-1 and group chats
- **A complete backend you can run yourself** — Firebase for auth and data,
  Supabase for storage and Edge Functions, with setup steps below

Use it to learn how a production-style chat app is put together, or as a
starting point for your own messaging app.

## About the developer

Hi, I am **Saad**, a 10th class Computer Science student from Pakistan.
I have been learning and building with computers since 2019 — games, apps,
3D modelling and graphic design. SaadChat is my biggest project so far: a
complete WhatsApp-style chat app that I built, tested on my own phone, and
now share openly so other students and developers can learn from it.

## Try the app (APK)

Do not want to build it yourself? Download the ready APK from the
[Releases page](https://github.com/SaadChat/SaadChat/releases), install it on
an Android phone, and log in with your Gmail — a 6-digit code will arrive by
email, like this:

<p align="center">
  <img src="docs/images/email-login-code-preview.jpg" width="360" alt="SaadChat login code email preview">
</p>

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

SaadChat was created by **Saad**, a 10th class Computer Science student from Pakistan.
