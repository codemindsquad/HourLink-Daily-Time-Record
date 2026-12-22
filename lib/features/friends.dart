import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/providers.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import 'moderation.dart';

class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key});
  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String? _busy;
  @override
  void dispose() {
    _search.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _action(String action, Json person) async {
    final id = person['id'] as String;
    if (action == 'block' &&
        !await confirm(
          context,
          title: 'Block ${person['display_name']}?',
          message: 'Your messages and DTRs will be hidden from each other across all groups. This also removes your friendship.',
          label: 'Block',
        ))
      return;
    if (!mounted) return;
    setState(() => _busy = id);
    await perform(
      context,
      () => ref.read(repositoryProvider).friendAction(action, id),
    );
    ref.invalidate(friendsProvider);
    ref.invalidate(groupsProvider);
    if (mounted) setState(() => _busy = null);
  }

  Widget _person(Json person, {Widget? trailing}) => ListTile(
    contentPadding: const EdgeInsets.symmetric(vertical: 6),
    leading: Avatar(person['display_name'] as String),
    title: Text(
      person['display_name'] as String,
      style: const TextStyle(fontWeight: FontWeight.w600),
    ),
    subtitle: Text(
      '@${person['username']}',
      style: const TextStyle(color: AppColors.muted, fontSize: 12),
    ),
    trailing: _busy == person['id']
        ? const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : trailing,
  );
  @override
  Widget build(BuildContext context) {
    final provider = friendsProvider(_query);
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(provider);
        await ref.read(provider.future);
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        children: [
          const PageHeading(
            'Better together.',
            'Find your friends. Keep each other going.',
          ),
          TextField(
            controller: _search,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Search by username (at least 3 characters)',
            ),
            onChanged: (value) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 350), () {
                if (mounted)
                  setState(() => _query = value.trim().toLowerCase());
              });
            },
          ),
          const SizedBox(height: 24),
          ref
              .watch(provider)
              .when(
                loading: () => const LoadingPanel(),
                error: (e, _) =>
                    ErrorPanel(e, retry: () => ref.invalidate(provider)),
                data: (data) {
                  final friends = jsonList(data['friends']),
                      incoming = jsonList(data['incoming']),
                      outgoing = jsonList(data['outgoing']),
                      blocked = jsonList(data['blocked']),
                      results = jsonList(data['search']);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_query.length >= 3) ...[
                        const Text(
                          'Search results',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (results.isEmpty)
                          const EmptyPanel(
                            icon: Icons.person_search_outlined,
                            title: 'No matches yet',
                            message: 'Try their exact username or its first few letters.',
                          )
                        else
                          Surface(
                            child: Column(
                              children: [
                                for (final p in results)
                                  _person(
                                    p,
                                    trailing:
                                        friends.any((f) => f['id'] == p['id'])
                                        ? const StatusPill('Friends')
                                        : outgoing.any(
                                            (f) => f['id'] == p['id'],
                                          )
                                        ? const StatusPill('Requested')
                                        : incoming.any(
                                            (f) => f['id'] == p['id'],
                                          )
                                        ? TextButton(
                                            onPressed: _busy != null
                                                ? null
                                                : () => _action('accept', p),
                                            child: const Text('Accept'),
                                          )
                                        : IconButton(
                                            tooltip: 'Send friend request',
                                            onPressed: _busy != null
                                                ? null
                                                : () => _action('request', p),
                                            icon: const Icon(
                                              Icons.person_add_alt_1_rounded,
                                              color: AppColors.blue,
                                            ),
                                          ),
                                  ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 24),
                      ],
                      if (incoming.isNotEmpty) ...[
                        Text(
                          'Friend requests · ${incoming.length}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Surface(
                          child: Column(
                            children: [
                              for (final p in incoming)
                                _person(
                                  p,
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Decline request',
                                        onPressed: _busy != null
                                            ? null
                                            : () => _action('decline', p),
                                        icon: const Icon(Icons.close_rounded),
                                      ),
                                      IconButton(
                                        tooltip: 'Accept request',
                                        onPressed: _busy != null
                                            ? null
                                            : () => _action('accept', p),
                                        icon: const Icon(
                                          Icons.check_circle_rounded,
                                          color: AppColors.blue,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                      Text(
                        'Your friends · ${friends.length}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (friends.isEmpty)
                        const EmptyPanel(
                          icon: Icons.people_outline_rounded,
                          title: 'Find your first friend',
                          message: 'Search for a username above. Once connected, you can invite each other to a group.',
                        )
                      else
                        Surface(
                          child: Column(
                            children: [
                              for (final p in friends)
                                _person(
                                  p,
                                  trailing: PopupMenuButton<String>(
                                    tooltip: 'Friend options',
                                    onSelected: (value) => value == 'report'
                                        ? reportPerson(
                                            context,
                                            ref,
                                            p['id'] as String,
                                          )
                                        : _action(value, p),
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 'unfriend',
                                        child: Text('Unfriend'),
                                      ),
                                      PopupMenuItem(
                                        value: 'report',
                                        child: Text('Report'),
                                      ),
                                      PopupMenuItem(
                                        value: 'block',
                                        child: Text('Block'),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (outgoing.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        const Text(
                          'Sent requests',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Surface(
                          child: Column(
                            children: [
                              for (final p in outgoing)
                                _person(
                                  p,
                                  trailing: TextButton(
                                    onPressed: _busy != null
                                        ? null
                                        : () => _action('cancel', p),
                                    child: const Text('Cancel'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (blocked.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        Surface(
                          child: ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: Text('Blocked people (${blocked.length})'),
                            children: [
                              for (final p in blocked)
                                _person(
                                  p,
                                  trailing: TextButton(
                                    onPressed: _busy != null
                                        ? null
                                        : () => _action('unblock', p),
                                    child: const Text('Unblock'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
        ],
      ),
    );
  }
}
