import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'repository.dart';

final repositoryProvider = Provider<HourLinkRepository>(
  (ref) => throw StateError('Repository must be supplied at startup.'),
);
final authProvider = StreamProvider<AuthState>(
  (ref) => ref.watch(repositoryProvider).client.auth.onAuthStateChange,
);
final profileProvider = FutureProvider<Profile>((ref) {
  ref.watch(authProvider);
  return ref.watch(repositoryProvider).profile();
});
final dashboardProvider = FutureProvider.autoDispose<DashboardData>((ref) {
  ref.watch(authProvider);
  final timer = Timer.periodic(
    const Duration(minutes: 1),
    (_) => ref.invalidateSelf(),
  );
  ref.onDispose(timer.cancel);
  return ref.watch(repositoryProvider).dashboard();
});
final recordsProvider = FutureProvider.autoDispose
    .family<DashboardData, String>((ref, month) {
      ref.watch(authProvider);
      return ref.watch(repositoryProvider).dashboard(month);
    });
final friendsProvider = FutureProvider.autoDispose.family<Json, String>((
  ref,
  query,
) {
  ref.watch(authProvider);
  return ref.watch(repositoryProvider).people(query);
});
final groupsProvider = FutureProvider.autoDispose<Json>((ref) {
  ref.watch(authProvider);
  final timer = Timer.periodic(
    const Duration(seconds: 20),
    (_) => ref.invalidateSelf(),
  );
  ref.onDispose(timer.cancel);
  return ref.watch(repositoryProvider).groups();
});
final googleProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(repositoryProvider).googleAvailable(),
);
void refreshTime(WidgetRef ref) {
  ref.invalidate(dashboardProvider);
  ref.invalidate(recordsProvider);
}
