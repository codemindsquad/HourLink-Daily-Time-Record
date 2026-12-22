import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/providers.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import 'profile.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});
  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController(),
      _password = TextEditingController(),
      _name = TextEditingController();
  bool _signup = false,
      _busy = false,
      _hidden = true,
      _accepted = false,
      _checkEmail = false;
  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_signup && !_accepted) {
      showMessage(
        context,
        'Please read and accept the privacy and community notice.',
      );
      return;
    }
    setState(() => _busy = true);
    final repo = ref.read(repositoryProvider);
    await perform(context, () async {
      if (_signup) {
        final result = await repo.client.auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          emailRedirectTo: repo.redirectUrl,
          data: {'full_name': _name.text.trim()},
        );
        if (mounted && result.session == null)
          setState(() => _checkEmail = true);
      } else {
        await repo.client.auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _reset() async {
    final email = await askText(
      context,
      title: 'Reset your password',
      initial: _email.text,
      hint: 'Your email address',
      label: 'Send reset email',
      maxLength: 254,
    );
    if (email == null || email.isEmpty || !mounted) return;
    final repo = ref.read(repositoryProvider);
    await perform(
      context,
      () => repo.client.auth.resetPasswordForEmail(
        email,
        redirectTo: repo.redirectUrl,
      ),
      success: 'If an account exists, a reset link is on its way.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final google = ref.watch(googleProvider).value ?? false;
    final form = Surface(
      padding: EdgeInsets.all(wide ? 36 : 24),
      child: _checkEmail
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.mark_email_read_outlined,
                  size: 40,
                  color: AppColors.blue,
                ),
                const SizedBox(height: 22),
                const Text(
                  'Check your inbox',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Text(
                  'We sent a confirmation link to ${_email.text.trim()}. Open it to finish creating your account.',
                  style: const TextStyle(color: AppColors.muted, height: 1.6),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => setState(() {
                    _checkEmail = false;
                    _signup = false;
                  }),
                  child: const Text('Back to sign in'),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() => _busy = true);
                          final repo = ref.read(repositoryProvider);
                          await perform(
                            context,
                            () => repo.client.auth.resend(
                              type: OtpType.signup,
                              email: _email.text.trim(),
                              emailRedirectTo: repo.redirectUrl,
                            ),
                            success: 'Confirmation email requested. Check your inbox and spam folder.',
                          );
                          if (mounted) setState(() => _busy = false);
                        },
                  child: const Text('Resend confirmation'),
                ),
              ],
            )
          : Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _signup ? 'Start your next chapter.' : 'Welcome back.',
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.8,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _signup
                        ? 'A little progress starts with one hour.'
                        : 'Your hours and your people, in one place.',
                    style: const TextStyle(color: AppColors.muted, height: 1.5),
                  ),
                  if (google) ...[
                    const SizedBox(height: 28),
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              await perform(
                                context,
                                () =>
                                    ref.read(repositoryProvider).googleSignIn(),
                              );
                              if (mounted) setState(() => _busy = false);
                            },
                      icon: const Icon(Icons.account_circle_outlined),
                      label: const Text('Continue with Google'),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Row(
                        children: [
                          Expanded(child: Divider()),
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              'or use your email',
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          Expanded(child: Divider()),
                        ],
                      ),
                    ),
                  ] else
                    const SizedBox(height: 28),
                  if (_signup) ...[
                    TextFormField(
                      controller: _name,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.name],
                      decoration: const InputDecoration(labelText: 'Your name'),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Enter your name'
                          : null,
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: 'Email address',
                      hintText: 'you@example.com',
                    ),
                    validator: (v) =>
                        v == null ||
                            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch(v.trim())
                        ? 'Enter a valid email address'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _password,
                    obscureText: _hidden,
                    autofillHints: [
                      _signup
                          ? AutofillHints.newPassword
                          : AutofillHints.password,
                    ],
                    onFieldSubmitted: (_) => _busy ? null : _submit(),
                    decoration: InputDecoration(
                      labelText: 'Password',
                      helperText: _signup
                          ? 'Use at least 12 characters.'
                          : null,
                      suffixIcon: IconButton(
                        tooltip: _hidden ? 'Show password' : 'Hide password',
                        onPressed: () => setState(() => _hidden = !_hidden),
                        icon: Icon(
                          _hidden
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (v) => v == null || v.isEmpty
                        ? 'Enter your password'
                        : _signup && v.length < 12
                        ? 'Use at least 12 characters'
                        : null,
                  ),
                  if (!_signup)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _busy ? null : _reset,
                        child: const Text('Forgot password?'),
                      ),
                    ),
                  if (_signup)
                    CheckboxListTile(
                      value: _accepted,
                      onChanged: (v) => setState(() => _accepted = v ?? false),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                        'I agree to the privacy and community notice.',
                        style: TextStyle(fontSize: 13),
                      ),
                      subtitle: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => showPrivacy(context),
                          child: const Text('Read notice'),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_signup ? 'Create account' : 'Sign in'),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        _signup
                            ? 'Already part of HourLink?'
                            : 'New to HourLink?',
                        style: const TextStyle(color: AppColors.muted),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() => _signup = !_signup),
                        child: Text(_signup ? 'Sign in' : 'Create an account'),
                      ),
                    ],
                  ),
                  Center(
                    child: TextButton(
                      onPressed: () => showPrivacy(context),
                      child: const Text(
                        'Privacy & community',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: EdgeInsets.all(wide ? 48 : 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - (wide ? 96 : 40),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: wide
                      ? Row(
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 80),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Brand(large: true),
                                    const SizedBox(height: 64),
                                    const StatusPill(
                                      'HOURS SHARED. PROGRESS TOGETHER.',
                                    ),
                                    const SizedBox(height: 24),
                                    const Text(
                                      'Make every\nhour count.',
                                      style: TextStyle(
                                        fontSize: 68,
                                        height: 1.04,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -3,
                                      ),
                                    ),
                                    const SizedBox(height: 24),
                                    const Text(
                                      'Keep track of your day. Stay close to your crew.\nBuild something you’re proud of, one hour at a time.',
                                      style: TextStyle(
                                        fontSize: 17,
                                        color: AppColors.muted,
                                        height: 1.7,
                                      ),
                                    ),
                                    const SizedBox(height: 48),
                                    Wrap(
                                      spacing: 24,
                                      runSpacing: 16,
                                      children: [
                                        _benefit(
                                          Icons.schedule_rounded,
                                          'Simple time tracking',
                                        ),
                                        _benefit(
                                          Icons.group_outlined,
                                          'Progress with friends',
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 60),
                                    const Text(
                                      'MADE FOR INTERNS. BUILT AROUND YOU.',
                                      style: TextStyle(
                                        fontSize: 10,
                                        letterSpacing: 1.6,
                                        color: AppColors.muted,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            SizedBox(width: 440, child: form),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Brand(large: true),
                            const SizedBox(height: 12),
                            const Text(
                              'Make every hour count.',
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 32),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 480),
                              child: form,
                            ),
                            const SizedBox(height: 24),
                            const Text(
                              'Your time. Your people. Your progress.',
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _benefit(IconData icon, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: AppColors.blue, size: 20),
      const SizedBox(width: 9),
      Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
      ),
    ],
  );
}

class RecoveryScreen extends ConsumerStatefulWidget {
  const RecoveryScreen({super.key});
  @override
  ConsumerState<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends ConsumerState<RecoveryScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Surface(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PageHeading(
                  'A fresh start.',
                  'Choose a new password for your account.',
                ),
                TextField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'New password',
                    helperText: 'At least 12 characters',
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          if (_password.text.length < 12) {
                            showMessage(context, 'Use at least 12 characters.');
                            return;
                          }
                          setState(() => _busy = true);
                          await perform(context, () async {
                            await ref
                                .read(repositoryProvider)
                                .client
                                .auth
                                .updateUser(
                                  UserAttributes(password: _password.text),
                                );
                          }, success: 'Password updated.');
                          if (mounted) setState(() => _busy = false);
                        },
                  child: Text(_busy ? 'Saving…' : 'Save password'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
