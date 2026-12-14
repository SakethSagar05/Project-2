// Screen 2: sign in / register / password reset (F1).
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../logic/logic.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;
  String? _error;
  String? _info;
  bool _googlePending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// If the user leaves the Google browser tab without finishing, Firebase
  /// never completes the call. When the app comes back and nothing signed in
  /// a few seconds later, stop the spinner so they can try again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_googlePending) return;
    Future.delayed(const Duration(seconds: 4), () {
      if (!mounted || !_googlePending || FirebaseAuth.instance.currentUser != null) return;
      setState(() {
        _googlePending = false;
        _busy = false;
        _info = 'Google sign-in was not finished. Tap the button to try again.';
      });
    });
  }

  String _authMessage(FirebaseAuthException e) => switch (e.code) {
        'invalid-credential' || 'wrong-password' || 'user-not-found' =>
          'Invalid email or password',
        'email-already-in-use' => 'An account already exists for that email',
        'weak-password' => 'Password must be at least 6 characters',
        'invalid-email' => 'Enter a valid email address',
        'network-request-failed' => 'No connection. Check your network and retry',
        'too-many-requests' => 'Too many attempts. Try again later',
        'operation-not-allowed' => 'Google sign-in is not enabled for this project',
        'account-exists-with-different-credential' =>
          'This email already uses a password. Sign in with your password',
        _ => e.message ?? e.code,
      };

  Future<void> _submit() async {
    setState(() {
      _error = null;
      _info = null;
    });
    if (!_form.currentState!.validate()) return; // T1: no account created
    setState(() => _busy = true);
    try {
      final auth = FirebaseAuth.instance;
      if (_register) {
        await auth.createUserWithEmailAndPassword(
            email: _email.text.trim(), password: _password.text);
      } else {
        await auth.signInWithEmailAndPassword(
            email: _email.text.trim(), password: _password.text);
      }
    } on FirebaseAuthException catch (e) {
      setState(() => _error = _authMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Google sign-in through Firebase Auth's provider flow (Custom Tab on
  /// Android). Needs the app's SHA-1 registered and the Google provider on.
  Future<void> _google() async {
    setState(() {
      _error = null;
      _info = null;
      _busy = true;
      _googlePending = true;
    });
    try {
      await FirebaseAuth.instance.signInWithProvider(GoogleAuthProvider());
    } on FirebaseAuthException catch (e) {
      if (mounted && e.code != 'web-context-canceled' && e.code != 'canceled') {
        setState(() => _error = _authMessage(e));
      }
    } finally {
      _googlePending = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    final err = validateEmail(_email.text);
    if (err != null) {
      setState(() => _error = 'Enter your email above to reset your password');
      return;
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: _email.text.trim());
      setState(() {
        _error = null;
        _info = 'Reset email sent to ${_email.text.trim()}';
      });
    } on FirebaseAuthException catch (e) {
      setState(() => _error = _authMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.auto_awesome, size: 48, color: t.colorScheme.primary),
                  const SizedBox(height: 8),
                  Text('FocusNFlow',
                      textAlign: TextAlign.center, style: t.textTheme.headlineMedium),
                  Text('Find a room. Form a group. Focus together.',
                      textAlign: TextAlign.center, style: t.textTheme.bodyMedium),
                  const SizedBox(height: 32),
                  TextFormField(
                    key: const Key('email'),
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                        labelText: 'Campus email', border: OutlineInputBorder()),
                    validator: validateEmail,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('password'),
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(
                        labelText: 'Password', border: OutlineInputBorder()),
                    validator: validatePassword,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: t.colorScheme.error)),
                  ],
                  if (_info != null) ...[
                    const SizedBox(height: 12),
                    Text(_info!, style: TextStyle(color: Colors.green.shade700)),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(
                            height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_register ? 'Create account' : 'Sign in'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _google,
                    icon: const Icon(Icons.account_circle_outlined),
                    label: const Text('Continue with Google'),
                  ),
                  TextButton(onPressed: _reset, child: const Text('Forgot password?')),
                  TextButton(
                    onPressed: () => setState(() {
                      _register = !_register;
                      _error = null;
                    }),
                    child: Text(_register
                        ? 'Have an account? Sign in'
                        : 'New here? Create an account'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
