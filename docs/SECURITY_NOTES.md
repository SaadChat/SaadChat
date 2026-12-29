# Security notes

## What is protected
- Text messages, photos, voice messages, videos, documents, locations and live locations in 1-to-1 chats and in groups are end-to-end encrypted (Signal Protocol for the text and for the file keys, AES-256-GCM for the files; files up to 25 MB). Private keys stay in the Android Keystore.
- Firestore rules: only chat members read a chat; a message can be created only as yourself; the other person can only
  move a message to delivered / read; you can delete or change only your own messages (and only for 15 minutes to edit).
- Login: 6-digit code (hashed on the server, expires in 10 minutes, limited tries and requests per email / device / IP).
  One device per account: a new login logs the old device out. A login code for a logged-in account goes to the logged-in phone.
- Server secrets (Firebase service account, Agora App Certificate, email key, Supabase service-role key) live only in
  Supabase secrets, never in the app. `python3 tools/check_no_secrets.py` checks the app folder before a release.
- Release build: R8 shrinks and obfuscates the Android code. Build the final app with
  `flutter build apk --release --obfuscate --split-debug-info=build/symbols` and keep `build/symbols` private (you need it
  to read crash reports). Backups are off (`allowBackup=false`).

## What is NOT protected yet (be honest with users)
- Statuses (text, photo, video) are NOT end-to-end encrypted: the server can read them. Forward previews are not encrypted either. Group messages are, but only when every member has the new version. The links of encrypted files are public but unguessable URLs
  on Supabase (the files themselves are encrypted). Un-encrypted media links are public and unguessable.
- Chat metadata (who writes to whom, when, message type) is visible to the server.
- Privacy choices (hidden photo / last seen) are applied by the app; Firestore cannot hide single fields.
- The screenshot block (Android FLAG_SECURE) does not stop another phone filming the screen, and does not work on rooted phones.
- The release build is still signed with the debug key: make your own keystore before publishing.
- Obfuscation makes reading the app harder but is not a secret store. The only values inside the app are public by
  design: the Supabase anon key, the Agora App ID and the Google web client ID.
- `libsignal` is AGPL-3.0 and its Dart wrapper has not had an independent audit: get a review before calling the app "secure".
