import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../models/app_user.dart';
import '../providers/providers.dart';
import '../services/firestore_service.dart';
import '../services/image_upload_service.dart';
import '../theme/app_theme.dart';
import '../utils/helpers.dart';
import '../utils/input_formatters.dart';
import '../widgets/user_avatar.dart';

/// One form for both "first login profile setup" and "Edit profile".
/// The @username can be chosen ONCE and is then permanent (read-only).
/// There is no phone number: your identity is the @username + your verified email.
class ProfileFormScreen extends ConsumerStatefulWidget {
  const ProfileFormScreen({super.key, required this.isSetup});

  final bool isSetup;

  @override
  ConsumerState<ProfileFormScreen> createState() => _ProfileFormScreenState();
}

class _ProfileFormScreenState extends ConsumerState<ProfileFormScreen> {
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _about = TextEditingController();
  final _picker = ImagePicker();

  File? _newPhoto;
  String _existingPhotoUrl = '';
  bool _usernameLocked = false;
  String _email = '';
  bool _loadedExisting = false;

  bool _busy = false;
  bool _checking = false;
  String? _usernameError;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _name.dispose();
    _username.dispose();
    _about.dispose();
    super.dispose();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Fill the form with what is already saved (edit, or a Phase 1 user who only needs a username).
  void _loadExisting(AppUser? me) {
    if (_loadedExisting || me == null) return;
    _loadedExisting = true;
    _name.text = me.name;
    _username.text = me.username;
    _about.text = me.about;
    _existingPhotoUrl = me.photoUrl;
    _usernameLocked = me.username.isNotEmpty;
    _email = me.email;
  }

  Future<void> _pickPhoto() async {
    try {
      final picked = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 80, maxWidth: 900);
      if (picked != null) setState(() => _newPhoto = File(picked.path));
    } catch (e) {
      _snack('Could not open the gallery.');
    }
  }

  void _onUsernameChanged(String value) {
    _debounce?.cancel();
    final problem = value.isEmpty ? null : validateUsername(value);
    setState(() {
      _usernameError = problem;
      _checking = problem == null && value.isNotEmpty;
    });
    if (problem != null || value.isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      final me = ref.read(currentUidProvider);
      if (me == null) return;
      try {
        final free = await ref.read(firestoreServiceProvider).isUsernameAvailable(value, me);
        if (!mounted || _username.text != value) return;
        setState(() {
          _checking = false;
          _usernameError = free ? null : '@$value is already taken. Try another one.';
        });
      } catch (_) {
        if (mounted) setState(() => _checking = false);
      }
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final username = _username.text.trim();
    if (name.isEmpty) {
      _snack('Please enter your name.');
      return;
    }
    final problem = _usernameLocked ? null : validateUsername(username);
    if (problem != null) {
      setState(() => _usernameError = problem);
      return;
    }
    final user = ref.read(authServiceProvider).currentUser;
    if (user == null) return;

    setState(() => _busy = true);
    try {
      var photoUrl = _existingPhotoUrl;
      final newPhoto = _newPhoto;
      if (newPhoto != null) {
        try {
          photoUrl = await ref.read(imageUploadServiceProvider).uploadImage(
                file: newPhoto,
                folder: 'profiles/${user.uid}',
              );
        } on ImageUploadException catch (e) {
          _snack('Photo not saved: ${e.message}');
        }
      }

      // The email comes from the verified login (never typed here).
      final loginEmail = await ref.read(authServiceProvider).currentEmail();
      final email = loginEmail.isNotEmpty ? loginEmail : _email;

      await ref.read(firestoreServiceProvider).saveProfile(
            uid: user.uid,
            name: name,
            username: username,
            email: email,
            photoUrl: photoUrl,
            about: _about.text.trim(),
            sessionId: ref.read(authServiceProvider).sessionId,
          );

      if (!mounted) return;
      if (!widget.isSetup) {
        _snack('Profile saved');
        if (context.canPop()) context.pop();
      }
      // In setup mode the app moves to the Chats screen by itself.
    } on UsernameTakenException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _usernameError = '${e.toString()} Try another one.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(myUserProvider).valueOrNull;
    _loadExisting(me);

    final shownEmail = _email.isNotEmpty ? _email : (me?.email ?? '');
    final subtext = AppColors.subtext(context);

    return Scaffold(
      appBar: AppBar(title: Text(widget.isSetup ? 'Set up your profile' : 'Edit profile')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.isSetup)
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: Text(
                    'Welcome! Tell people who you are.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.text(context)),
                  ),
                ),
              Center(
                child: GestureDetector(
                  onTap: _busy ? null : _pickPhoto,
                  child: Stack(
                    children: [
                      if (_newPhoto != null)
                        CircleAvatar(radius: 62, backgroundImage: FileImage(_newPhoto!))
                      else
                        UserAvatar(name: _name.text, photoUrl: _existingPhotoUrl, radius: 62),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: CircleAvatar(
                          radius: 21,
                          backgroundColor: AppColors.primary,
                          child: const Icon(Icons.camera_alt, color: Colors.white, size: 21),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Center(child: Text('Tap to choose a photo', style: TextStyle(color: subtext))),
              const SizedBox(height: 28),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                maxLength: 30,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Display name',
                  counterText: '',
                  prefixIcon: Icon(Icons.person_outline),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _username,
                enabled: !_usernameLocked,
                maxLength: 20,
                autocorrect: false,
                inputFormatters: [
                  LowerCaseTextFormatter(),
                  FilteringTextInputFormatter.allow(RegExp(r'[a-z0-9_]')),
                ],
                onChanged: _onUsernameChanged,
                decoration: InputDecoration(
                  labelText: 'Username',
                  counterText: '',
                  prefixText: '@',
                  prefixIcon: const Icon(Icons.alternate_email),
                  helperText: _usernameLocked
                      ? 'Your @username is permanent and cannot be changed.'
                      : 'Choose carefully: you can set it only ONCE. 3-20 characters: a-z, 0-9, _',
                  errorText: _usernameError,
                  suffixIcon: _usernameLocked
                      ? const Icon(Icons.lock_outline)
                      : _checking
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : (_usernameError == null && _username.text.length >= 3
                          ? const Icon(Icons.check_circle, color: AppColors.accent)
                          : null),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _about,
                maxLength: 140,
                maxLines: 2,
                minLines: 1,
                decoration: const InputDecoration(
                  labelText: 'About (optional)',
                  prefixIcon: Icon(Icons.info_outline),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surface(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.divider(context)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.verified_user, color: AppColors.accent),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Verified email', style: TextStyle(fontSize: 12, color: subtext)),
                          const SizedBox(height: 2),
                          Text(
                            shownEmail.isNotEmpty ? shownEmail : 'Your Gmail address (verified at login)',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.text(context)),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.lock_outline, size: 18, color: subtext),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              ElevatedButton(
                onPressed: (_busy || _checking) ? null : _save,
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Text(widget.isSetup ? 'Continue' : 'Save', style: const TextStyle(fontSize: 16)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
