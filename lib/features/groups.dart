import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/models.dart';
import '../core/providers.dart';
import '../core/theme.dart';
import '../widgets/common.dart';

const sharingNotice =
    'Joining shares your time records with current group members. Only records started after both you and the viewer joined are visible. Members can view your DTR but cannot edit it. Leaving or removal ends access through this group; other shared groups may still grant access. Previously saved screenshots cannot be recalled.';

class GroupsScreen extends ConsumerWidget {
  const GroupsScreen({super.key});
  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final id = await showDialog<String>(
      context: context,
      builder: (_) => const CreateGroupDialog(),
    );
    if (id != null && context.mounted) {
      ref.invalidate(groupsProvider);
      context.push('/group/$id');
    }
  }

  Future<void> _respond(
    BuildContext context,
    WidgetRef ref,
    Json invitation,
    bool accept,
  ) async {
    if (accept &&
        !await confirm(
          context,
          title: 'Join ${invitation['group_name']}?',
          message: sharingNotice,
          label: 'Agree & join',
        ))
      return;
    if (!context.mounted) return;
    final ok = await perform(
      context,
      () => ref
          .read(repositoryProvider)
          .respondInvitation(invitation['id'] as String, accept),
    );
    ref.invalidate(groupsProvider);
    if (ok && accept && context.mounted)
      context.push('/group/${invitation['group_id']}');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => RefreshIndicator(
    onRefresh: () async {
      ref.invalidate(groupsProvider);
      await ref.read(groupsProvider.future);
    },
    child: ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
      children: [
        const PageHeading(
          'Your circles.',
          'A shared space for your hours and conversations.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () => _create(context, ref),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Create a group'),
          ),
        ),
        const SizedBox(height: 24),
        ref
            .watch(groupsProvider)
            .when(
              loading: () => const LoadingPanel(),
              error: (e, _) =>
                  ErrorPanel(e, retry: () => ref.invalidate(groupsProvider)),
              data: (data) {
                final groups = jsonList(data['groups']),
                    invites = jsonList(data['invitations']);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (invites.isNotEmpty) ...[
                      const Text(
                        'You’re invited',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final invite in invites)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Surface(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  invite['group_name'] as String,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${(invite['inviter'] as Map)['display_name']} invited you',
                                  style: const TextStyle(
                                    color: AppColors.muted,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Wrap(
                                  spacing: 12,
                                  children: [
                                    FilledButton(
                                      onPressed: () =>
                                          _respond(context, ref, invite, true),
                                      child: const Text('Review & join'),
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          _respond(context, ref, invite, false),
                                      child: const Text('Decline'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 16),
                    ],
                    if (groups.isEmpty)
                      const EmptyPanel(
                        icon: Icons.forum_outlined,
                        title: 'Make room for your crew',
                        message: 'Create a group, invite your friends, and follow each other’s progress. Your time records stay private until you join a group.',
                      )
                    else
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final columns = constraints.maxWidth > 700 ? 2 : 1;
                          return Wrap(
                            spacing: 16,
                            runSpacing: 16,
                            children: [
                              for (final group in groups)
                                SizedBox(
                                  width:
                                      (constraints.maxWidth -
                                          (columns - 1) * 16) /
                                      columns,
                                  child: Card(
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(24),
                                      onTap: () =>
                                          context.push('/group/${group['id']}'),
                                      child: Padding(
                                        padding: const EdgeInsets.all(24),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.all(
                                                    14,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: AppColors.paleBlue,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          16,
                                                        ),
                                                  ),
                                                  child: const Icon(
                                                    Icons.forum_rounded,
                                                    color: AppColors.blue,
                                                  ),
                                                ),
                                                const Spacer(),
                                                const Icon(
                                                  Icons.arrow_outward_rounded,
                                                  color: AppColors.muted,
                                                  size: 20,
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 24),
                                            Text(
                                              group['name'] as String,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 22,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: -.4,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              (group['description'] as String)
                                                      .isEmpty
                                                  ? 'Your shared space for a good day’s work.'
                                                  : group['description']
                                                        as String,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: AppColors.muted,
                                                height: 1.5,
                                              ),
                                            ),
                                            const SizedBox(height: 22),
                                            Row(
                                              children: [
                                                const Icon(
                                                  Icons.people_outline_rounded,
                                                  size: 17,
                                                  color: AppColors.muted,
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  '${group['member_count']} members',
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    color: AppColors.muted,
                                                  ),
                                                ),
                                                const Spacer(),
                                                if (group['creator_id'] ==
                                                    ref
                                                        .read(
                                                          repositoryProvider,
                                                        )
                                                        .userId)
                                                  const StatusPill('Creator'),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                  ],
                );
              },
            ),
      ],
    ),
  );
}

class CreateGroupDialog extends ConsumerStatefulWidget {
  const CreateGroupDialog({super.key});
  @override
  ConsumerState<CreateGroupDialog> createState() => _CreateGroupDialogState();
}

class _CreateGroupDialogState extends ConsumerState<CreateGroupDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _description = TextEditingController();
  bool _consent = false, _busy = false;
  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_form.currentState!.validate()) return;
    if (!_consent) {
      showMessage(
        context,
        'Please agree to share your DTR with group members.',
      );
      return;
    }
    setState(() => _busy = true);
    await perform(context, () async {
      final id = await ref
          .read(repositoryProvider)
          .createGroup(_name.text.trim(), _description.text.trim());
      if (mounted) Navigator.pop(context, id);
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('A space for your crew'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Group name',
                  hintText: 'For example, The Intern Circle',
                ),
                maxLength: 60,
                validator: (v) => (v ?? '').trim().length < 3
                    ? 'Use at least 3 characters'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _description,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                ),
                maxLines: 2,
                maxLength: 300,
              ),
              const SizedBox(height: 12),
              const Text(
                sharingNotice,
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 12,
                  height: 1.6,
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _consent,
                onChanged: (v) => setState(() => _consent = v ?? false),
                title: const Text(
                  'I agree to share my DTR in this group.',
                  style: TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _busy ? null : _create,
        child: Text(_busy ? 'Creating…' : 'Create group'),
      ),
    ],
  );
}
