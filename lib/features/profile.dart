import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/models.dart';
import '../core/providers.dart';
import '../core/theme.dart';
import '../widgets/common.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key, this.onboarding = false, this.initial});
  final bool onboarding;
  final Profile? initial;
  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(),
      _username = TextEditingController(),
      _hours = TextEditingController();
  String _zone = 'Asia/Manila';
  bool _loaded = false, _busy = false;
  static const _zones = [
    'Asia/Manila',
    'Asia/Singapore',
    'Asia/Tokyo',
    'Asia/Kolkata',
    'Australia/Sydney',
    'Europe/London',
    'America/New_York',
    'America/Los_Angeles',
    'UTC',
  ];
  void _load(Profile p) {
    if (_loaded) return;
    _name.text = p.name == 'Friend' ? '' : p.name;
    _username.text = p.username ?? '';
    _hours.text = p.targetHours.toString();
    _zone = p.timezone;
    _loaded = true;
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _hours.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final ok = await perform(
      context,
      () => ref
          .read(repositoryProvider)
          .saveProfile(
            _username.text.trim().toLowerCase(),
            _name.text.trim(),
            int.parse(_hours.text),
            _zone,
          ),
      success: widget.onboarding ? null : 'Profile updated.',
    );
    if (ok) {
      ref.invalidate(profileProvider);
      refreshTime(ref);
      if (mounted && widget.onboarding) context.go('/');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _deleteAccount() async {
    final answer = await askText(
      context,
      title: 'Delete your account?',
      hint: 'Type DELETE',
      label: 'Continue',
      maxLength: 6,
    );
    if (answer != 'DELETE' || !mounted) return;
    if (!await confirm(
          context,
          title: 'Permanently delete your account?',
          message: 'Your profile, time records, edit history, friendships, memberships, and chat messages will be deleted. This cannot be undone. Any groups you created will pass to another current member.',
          label: 'Delete account',
          destructive: true,
        ) ||
        !mounted)
      return;
    setState(() => _busy = true);
    await perform(context, () => ref.read(repositoryProvider).deleteAccount());
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.initial ?? ref.watch(profileProvider).value;
    if (profile == null) return const Scaffold(body: LoadingPanel());
    _load(profile);
    return Scaffold(
      appBar: AppBar(
        title: const Brand(),
        leading: widget.onboarding
            ? null
            : BackButton(onPressed: () => context.go('/')),
        automaticallyImplyLeading: !widget.onboarding,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              PageHeading(
                widget.onboarding ? 'Let’s make this yours.' : 'Your profile',
                widget.onboarding
                    ? 'Choose how friends find you and set your first goal.'
                    : 'A few details that make HourLink yours.',
              ),
              Surface(
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Avatar(profile.name, radius: 32),
                      ),
                      const SizedBox(height: 24),
                      TextFormField(
                        controller: _name,
                        decoration: const InputDecoration(
                          labelText: 'Display name',
                        ),
                        maxLength: 60,
                        validator: (v) => v == null || v.trim().isEmpty
                            ? 'Enter your name'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _username,
                        decoration: const InputDecoration(
                          labelText: 'Username',
                          prefixText: '@',
                          helperText: '3–24 letters, numbers, or underscores',
                        ),
                        validator: (v) =>
                            !RegExp(r'^[a-z0-9_]{3,24}$')
                                .hasMatch((v ?? '').trim().toLowerCase())
                            ? 'Choose a valid username'
                            : null,
                      ),
                      const SizedBox(height: 24),
                      TextFormField(
                        controller: _hours,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Required internship hours',
                          suffixText: 'hours',
                        ),
                        validator: (v) {
                          final n = int.tryParse(v ?? '');
                          return n == null || n < 1 || n > 10000
                              ? 'Enter 1–10,000 hours'
                              : null;
                        },
                      ),
                      const SizedBox(height: 24),
                      DropdownButtonFormField<String>(
                        initialValue: _zone,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Time zone',
                        ),
                        items: [
                          for (final zone in {..._zones, _zone})
                            DropdownMenuItem(
                              value: zone,
                              child: Text(zone.replaceAll('_', ' ')),
                            ),
                        ],
                        onChanged: (v) => setState(() => _zone = v!),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Daily and weekly totals use this time zone. Weeks begin on Monday.',
                        style: TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 28),
                      FilledButton(
                        onPressed: _busy ? null : _save,
                        child: Text(
                          _busy
                              ? 'Saving…'
                              : widget.onboarding
                              ? 'Let’s get started'
                              : 'Save changes',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Surface(
                child: Column(
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: const Text('Privacy & community'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => showPrivacy(context),
                    ),
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.logout_rounded),
                      title: const Text('Sign out'),
                      onTap: _busy
                          ? null
                          : () => perform(
                              context,
                              () => ref
                                  .read(repositoryProvider)
                                  .client
                                  .auth
                                  .signOut(),
                            ),
                    ),
                    if (!widget.onboarding) ...[
                      const Divider(),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.delete_outline_rounded,
                          color: Theme.of(context).colorScheme.error,
                        ),
                        title: Text(
                          'Delete account',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                        onTap: _busy ? null : _deleteAccount,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const Center(
                child: Text(
                  'HourLink 0.1 · Private beta',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void showPrivacy(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Privacy & community'),
    content: const SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Text(
          'Your hours belong to you. Only you can add, correct, or delete your DTR. Corrections keep an edit history. Hours are self-reported and are not certified attendance.\n\n'
          'Joining a group shares your DTR with its current members. Shared records begin after both you and the viewer joined. Leaving or removal ends access through that group. Other shared groups can still grant access. Previously saved screenshots cannot be recalled.\n\n'
          'Blocking hides your messages and DTR from each other, across all groups. Keep conversations respectful. Harassment, threats, spam, and inappropriate content are not allowed. Use Report on a person or message to request review.\n\n'
          'The group creator manages its details; members vote on removals. A removal vote lasts 48 hours, needs at least half of eligible members to participate, and requires more than two thirds yes votes.\n\n'
          'HourLink stores your account, profile, time records, edit history, friendships, group memberships, messages, and reports to provide these features. This beta does not collect location or photo proof. Your public username can be found by other signed-in users.\n\n'
          'You can delete your account from Profile. This removes your personal app data and messages. Operational backups expire according to the hosting provider’s retention schedule. Group ownership passes to a remaining member.',
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Got it'),
      ),
    ],
  ),
);
