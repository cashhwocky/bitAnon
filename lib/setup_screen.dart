import 'dart:math';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BitAnonUser {
  final String displayName;
  final String? email;
  final String? photoUrl;
  final bool isAnon;

  const BitAnonUser({
    required this.displayName,
    this.email,
    this.photoUrl,
    required this.isAnon,
  });

  static Future<BitAnonUser?> loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString('bitanon_name');
    if (name == null || name.isEmpty) return null;
    return BitAnonUser(
      displayName: name,
      email: prefs.getString('bitanon_email'),
      photoUrl: prefs.getString('bitanon_photo'),
      isAnon: prefs.getBool('bitanon_is_anon') ?? true,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('bitanon_name', displayName);
    await prefs.setBool('bitanon_is_anon', isAnon);
    if (email != null) {
      await prefs.setString('bitanon_email', email!);
    } else {
      await prefs.remove('bitanon_email');
    }
    if (photoUrl != null) {
      await prefs.setString('bitanon_photo', photoUrl!);
    } else {
      await prefs.remove('bitanon_photo');
    }
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('bitanon_name');
    await prefs.remove('bitanon_email');
    await prefs.remove('bitanon_photo');
    await prefs.remove('bitanon_is_anon');
  }
}

class AuthGate extends StatefulWidget {
  final Widget child;
  final String? serverClientId;

  const AuthGate({
    super.key,
    required this.child,
    this.serverClientId,
  });

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  BitAnonUser? _user;
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    BitAnonUser.loadSaved().then((saved) {
      if (mounted) {
        setState(() {
          _user = saved;
          _checking = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(backgroundColor: Color(0xFF000000));
    }
    if (_user == null) {
      return SetupScreen(
        serverClientId: widget.serverClientId,
        onAuthenticated: (u) => setState(() => _user = u),
      );
    }
    return widget.child;
  }
}

class SetupScreen extends StatefulWidget {
  final void Function(BitAnonUser user) onAuthenticated;
  final String? serverClientId;

  const SetupScreen({
    super.key,
    required this.onAuthenticated,
    this.serverClientId,
  });

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  bool _loading = false;
  bool _googleReady = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initGoogleSignIn();
  }

  Future<void> _initGoogleSignIn() async {
    try {
      await GoogleSignIn.instance.initialize(
        serverClientId: widget.serverClientId,
      );
      if (mounted) setState(() => _googleReady = true);
    } catch (e) {
      if (mounted) setState(() => _error = 'Google Sign-In init failed: $e');
    }
  }

  Future<void> _continueWithGoogle() async {
    if (!_googleReady) {
      setState(() => _error = 'Google Sign-In is still initializing...');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final account = await GoogleSignIn.instance.authenticate();
      final user = BitAnonUser(
        displayName: account.displayName?.trim().isNotEmpty == true
            ? account.displayName!.trim()
            : account.email.split('@').first,
        email: account.email,
        photoUrl: account.photoUrl,
        isAnon: false,
      );
      await user.save();
      if (mounted) widget.onAuthenticated(user);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Google sign-in canceled or failed.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _continueAsAnon() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final tag = 1000 + Random().nextInt(9000);
    final user = BitAnonUser(
      displayName: 'Anon#$tag',
      isAnon: true,
    );
    await user.save();
    if (mounted) {
      setState(() => _loading = false);
      widget.onAuthenticated(user);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Center(
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: Icon(
                    Icons.masks_rounded,
                    size: 44,
                    color: cs.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                'Welcome to bitAnon',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                'Save your profile with Google or jump straight in anonymously.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: _loading ? null : _continueWithGoogle,
                icon: const Icon(Icons.account_circle_rounded),
                label: const Text(
                  'Continue with Google',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _loading ? null : _continueAsAnon,
                icon: const Icon(Icons.visibility_off_rounded),
                label: const Text(
                  'Continue as Anon',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  side: BorderSide(color: cs.outlineVariant),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
              if (_loading) ...[
                const SizedBox(height: 18),
                const LinearProgressIndicator(),
              ],
              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.error, fontSize: 13),
                ),
              ],
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
