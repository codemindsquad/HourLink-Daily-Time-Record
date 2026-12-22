import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/providers.dart';
import 'core/theme.dart';
import 'features/auth.dart';
import 'features/today.dart';
import 'features/records.dart';
import 'features/friends.dart';
import 'features/groups.dart';
import 'features/group_detail.dart';
import 'features/profile.dart';
import 'widgets/common.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  var recovering = false;
  ref.listen(authProvider, (_, next) {
    final event = next.value?.event;
    if (event == AuthChangeEvent.passwordRecovery) recovering = true;
    if (event == AuthChangeEvent.userUpdated ||
        event == AuthChangeEvent.signedOut)
      recovering = false;
    refresh.value++;
  });
  final router = GoRouter(
    refreshListenable: refresh,
    redirect: (context, state) {
      final signedIn =
          ref.read(repositoryProvider).client.auth.currentSession != null;
      if (!signedIn)
        return state.matchedLocation == '/signin' ? null : '/signin';
      if (recovering)
        return state.matchedLocation == '/recover' ? null : '/recover';
      if (state.matchedLocation == '/signin' ||
          state.matchedLocation == '/recover')
        return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/signin', builder: (_, __) => const AuthScreen()),
      GoRoute(path: '/recover', builder: (_, __) => const RecoveryScreen()),
      GoRoute(
        path: '/',
        builder: (_, __) => const ProfileGate(child: HomeShell()),
      ),
      GoRoute(
        path: '/profile',
        builder: (_, __) => const ProfileGate(child: ProfileScreen()),
      ),
      GoRoute(
        path: '/group/:id',
        builder: (_, state) => ProfileGate(
          child: GroupDetailScreen(groupId: state.pathParameters['id']!),
        ),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  ref.onDispose(refresh.dispose);
  return router;
});

class HourLinkApp extends ConsumerWidget {
  const HourLinkApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: 'HourLink · Daily Time Record',
    debugShowCheckedModeBanner: false,
    theme: hourLinkTheme(),
    routerConfig: ref.watch(routerProvider),
  );
}

class ProfileGate extends ConsumerWidget {
  const ProfileGate({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(profileProvider)
      .when(
        data: (profile) => profile.isComplete
            ? child
            : ProfileScreen(onboarding: true, initial: profile),
        loading: () => const Scaffold(body: LoadingPanel()),
        error: (error, _) => Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ErrorPanel(
                    error,
                    retry: () => ref.invalidate(profileProvider),
                  ),
                  TextButton(
                    onPressed: () =>
                        ref.read(repositoryProvider).client.auth.signOut(),
                    child: const Text('Sign out'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});
  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _selected = 0;
  static const _labels = ['Today', 'My DTR', 'Groups', 'Friends'];
  static const _icons = [
    Icons.space_dashboard_rounded,
    Icons.calendar_month_rounded,
    Icons.forum_rounded,
    Icons.people_alt_rounded,
  ];
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final profile = ref.watch(profileProvider).value;
    final pages = [
      TodayScreen(onRecords: () => setState(() => _selected = 1)),
      const RecordsScreen(),
      const GroupsScreen(),
      const FriendsScreen(),
    ];
    return Scaffold(
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _selected,
              onDestinationSelected: (i) => setState(() => _selected = i),
              destinations: [
                for (var i = 0; i < 4; i++)
                  NavigationDestination(
                    icon: Icon(_icons[i]),
                    label: _labels[i],
                  ),
              ],
            ),
      body: SafeArea(
        child: Row(
          children: [
            if (wide)
              Container(
                width: 236,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(right: BorderSide(color: AppColors.line)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Brand(),
                      ),
                      const SizedBox(height: 40),
                      const Text(
                        'YOUR WORKSPACE',
                        style: TextStyle(
                          fontSize: 10,
                          letterSpacing: 1.8,
                          color: AppColors.muted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 16),
                      for (var i = 0; i < 4; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            selectedTileColor: AppColors.paleBlue,
                            selectedColor: AppColors.blue,
                            selected: _selected == i,
                            leading: Icon(_icons[i], size: 21),
                            title: Text(
                              _labels[i],
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            onTap: () => setState(() => _selected = i),
                          ),
                        ),
                      const Spacer(),
                      const Text(
                        'A little progress,\nevery single day.',
                        style: TextStyle(
                          color: AppColors.muted,
                          height: 1.7,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 20),
                      const StatusPill('PRIVATE BETA'),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: wide ? 40 : 20,
                      vertical: 16,
                    ),
                    child: Row(
                      children: [
                        if (!wide)
                          const Brand()
                        else
                          const Text(
                            'DAILY TIME RECORD',
                            style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 2,
                              fontWeight: FontWeight.w600,
                              color: AppColors.muted,
                            ),
                          ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Profile and settings',
                          onPressed: () => context.push('/profile'),
                          icon: Avatar(profile?.name ?? 'Friend', radius: 20),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1180),
                        child: pages[_selected],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
