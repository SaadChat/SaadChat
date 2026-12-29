import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/app_theme.dart';
import 'e2ee_providers.dart';

/// What the screen needs: who the other person is.
class SafetyArgs {
  const SafetyArgs({required this.peerUid, required this.peerName});

  final String peerUid;
  final String peerName;
}

/// "Verify security code": shows the safety number of you + the other person.
/// Compare it with the other person (read it out, or meet in person). If both phones show the SAME
/// number, nobody is intercepting the chat. If it CHANGES later, the other person got new keys
/// (new phone / reinstall), or somebody is in the middle: verify again.
class SafetyNumberScreen extends ConsumerStatefulWidget {
  const SafetyNumberScreen({super.key, required this.args});

  final SafetyArgs args;

  @override
  ConsumerState<SafetyNumberScreen> createState() => _SafetyNumberScreenState();
}

class _SafetyNumberScreenState extends ConsumerState<SafetyNumberScreen> {
  String? _number;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = ref.read(e2eeServiceProvider);
    if (service == null) {
      setState(() {
        _loading = false;
        _error = 'Encryption is switched off.';
      });
      return;
    }
    try {
      final value = await service.safetyNumberWith(widget.args.peerUid);
      if (!mounted) return;
      setState(() {
        _number = value;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not make the safety number.';
      });
    }
  }

  /// "123456789012..." -> rows of 4 groups of 5 digits.
  List<String> _rows(String digits) {
    final groups = <String>[];
    for (var i = 0; i < digits.length; i += 5) {
      groups.add(digits.substring(i, i + 5 > digits.length ? digits.length : i + 5));
    }
    final rows = <String>[];
    for (var i = 0; i < groups.length; i += 4) {
      rows.add(groups.sublist(i, i + 4 > groups.length ? groups.length : i + 4).join('   '));
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.args.peerName;
    return Scaffold(
      appBar: AppBar(title: const Text('Verify security code')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _number == null
                ? Center(child: Text(_error ?? '$name has not turned on encryption yet.', textAlign: TextAlign.center))
                : ListView(
                    children: [
                      const Icon(Icons.lock, size: 48, color: AppColors.accent),
                      const SizedBox(height: 16),
                      Text(
                        'Compare this number with $name. If it is the same on both phones, your chat is private.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      for (final row in _rows(_number!))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: SelectableText(
                            row,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 22, fontFamily: 'monospace', letterSpacing: 1.5),
                          ),
                        ),
                    ],
                  ),
      ),
    );
  }
}
