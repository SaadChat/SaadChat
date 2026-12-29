# SaadChat 2.0.0

A chat app (Flutter + Firebase + Supabase + Agora). Created by Saad.

Your private files are NOT in this package and are never touched when you copy it over your project:
`lib/config/app_keys.dart`, `lib/config/storage_config.dart`, `lib/config/auth_config.dart`,
`android/app/google-services.json`, `.firebaserc` and `android/gradle/wrapper/gradle-wrapper.properties`.

## Install (do these in order)

1. Copy this package over your project (the private files above stay as they are).
2. **Supabase > SQL Editor**, run these files once each, in order (skip the ones you already ran):
   `supabase/migrations/20261130000000_email_otp.sql`, `20261201000000_login_code_device.sql`,
   `20261203000000_any_file_type.sql` (allows every file type up to 50 MB: needed for videos and documents).
3. **Firebase > Firestore > Rules:** paste `firebase/firestore.rules` and publish.
4. **Supabase functions** (deploy again, the code changed):
   `supabase functions deploy email-otp`, `send-push --no-verify-jwt`, `agora-token --no-verify-jwt`,
   `join-group --no-verify-jwt`, `delete-account --no-verify-jwt`.
5. `flutter pub get`, `flutter analyze`, `flutter run`.
   New packages need internet (libsignal downloads its native library while building). Android minSdk is 24.
   If the build fails because of libsignal, set `AppConfig.e2eeEnabled = false` (lib/config/app_config.dart).
6. Before a public release: `python3 tools/check_no_secrets.py`, then
   `flutter build apk --release --obfuscate --split-debug-info=build/symbols` (keep `build/symbols` private).

## What the app does

- **Login:** Gmail + 6-digit code, or Google. One device per account. If the account is already open on a phone,
  the code appears INSIDE the SaadChat app on that phone (also as a notification); "Try another way" sends it to the Gmail.
  A phone counts as logged in while the account has a live session (no push token needed).
- **Messages:** text, photo, video, voice, **documents of any type** (PDF, ZIP, Word ... up to 50 MB),
  **location** and **live location** (15 min / 1 hour / 8 hours, on a map), reply, forward, edit (15 min), emoji reactions,
  delete for me / for everyone, star, view once (photo, video, voice) with screenshot / recording block,
  **link preview cards**, typing, ticks (1-to-1: sent / delivered / read; groups: delivered to all / read by all).
- **Disappearing messages:** 24 hours, 7 days, 90 days (chat menu).
- **Groups:** admins (make / remove), permissions (who adds, who edits, who sends), invite links, up to 256 members,
  **group calls up to 8 people**.
- **Calls:** voice and video (Agora), call logs in the chat, missed-call notification.
- **Status:** text, photo, video (30 s), 24 hours, shown to the people you chat with.
- **Privacy:** hide last seen / photo, read receipts off, block / report, archive, "Block screenshots" switch,
  sign out of all devices, delete my account.
- **End-to-end encryption** (Signal Protocol through `libsignal`): text, photos, voice, video, documents, locations and
  live locations, link cards - in 1-to-1 chats and in groups (when every member has this version). Keys live in the
  Android Keystore. Safety number: chat menu > "Verify security code".

## Honest status (read this)

- **Nothing here has been compiled or run by the author of this package.** What was checked: every Dart file parses with the
  real Dart parser, the server functions parse, the Firestore rules brackets balance, no secrets are in the package,
  unit tests were written. `flutter analyze`, the unit tests and the app itself must still be run by you.
  If `flutter analyze` prints errors, send them: they are usually small.
- **Not end-to-end encrypted:** **status** (text / photo / video), the chat list, who talks to whom and when, and
  statuses' audience. Old encrypted files stay on Supabase as encrypted bytes; un-encrypted media links are public but unguessable.
- Encrypted files are limited to 25 MB (the whole file is encrypted in memory). Bigger files are refused in an encrypted chat.
- A phone that gets a NEW login makes new keys: old encrypted messages cannot be read on it (no chat backup exists).
- Live location sends while the app process is alive (a notification keeps it alive). If the app is killed, sharing stops and
  the other person sees "Live location ended" at the end time.
- Link preview: made on the sender's phone (the message waits up to 4 seconds). The preview picture is loaded by the receiver's
  phone from the website, so the website sees that phone's address.
- Disappearing messages: pictures, videos and files already uploaded to Supabase cannot be deleted by the app.
- Group calls with 5 to 8 people are drawn in a smaller grid; bandwidth and phone speed limit the quality. Not load-tested.
- The map uses OpenStreetMap tiles (no key needed). For a big public launch use your own tile server.
- Not built (WhatsApp has them, SaadChat does not): several devices on one account (one device by design), chat backup and
  restore, stickers and GIFs, polls, channels and communities, contact cards, payments.
- The release build is still signed with the debug key: make your own keystore before publishing.
- `libsignal` is AGPL-3.0 and its Dart wrapper has no independent audit. Get a security review before you tell users the
  app is "secure". Publishing the app means publishing its source code under the AGPL-3.0.

## Test checklist (two or three phones)

1. Login on phone B while phone A is logged in: phone A shows the code screen; "Try another way" sends the Gmail.
2. Text, photo, video, voice, a PDF and a ZIP between two phones: both sides can open them. Check in Firestore: encrypted
   messages have an empty `text` and an `enc` field.
3. Location, then "live location for 15 minutes": the other phone sees the marker move; Stop sharing ends it.
4. Send a message with a link: the card appears. Turn on disappearing messages (24 hours): new messages carry the timer.
5. Group of 3: text, photo, document; group ticks: one tick, two grey when all received, blue when all read.
6. Group call with 3 to 5 people; remove a member and check that he cannot read new messages.
7. Settings: Privacy, Starred, Block screenshots, Join a group with a code, Delete my account (use a test account).
