import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'models.dart';

class HourLinkRepository {
  HourLinkRepository(
    this.client, {
    required this.url,
    required this.publishableKey,
  });
  final SupabaseClient client;
  final String url, publishableKey;
  static const _uuid = Uuid();
  String? get userId => client.auth.currentUser?.id;
  String get redirectUrl => kIsWeb
      ? Uri.base.resolve('/').toString().split('#').first
      : 'app.hourlink://login-callback/';
  Future<dynamic> rpc(String name, [Json params = const {}]) =>
      client.rpc(name, params: params).timeout(const Duration(seconds: 25));
  Future<Json> mapRpc(String name, [Json params = const {}]) async =>
      Map<String, dynamic>.from(await rpc(name, params) as Map);
  Future<Profile> profile() async => Profile.fromJson(
    await client.from('profiles').select().eq('id', userId!).single(),
  );
  Future<void> saveProfile(
    String username,
    String name,
    int hours,
    String zone,
  ) async {
    await rpc('profile_update', {
      'p_username': username,
      'p_display_name': name,
      'p_target_hours': hours,
      'p_timezone': zone,
    });
  }

  Future<DashboardData> dashboard([String? month]) async {
    final params = <String, dynamic>{};
    if (month != null) {
      final first = DateTime.parse('$month-01');
      final last = DateTime(first.year, first.month + 1, 0);
      params.addAll({'p_from': '$month-01', 'p_to': '$month-${last.day}'});
    }
    return DashboardData.fromJson(await mapRpc('dashboard', params));
  }

  Future<void> clockAction(String action) async {
    final params = {'p_action': action, 'p_request_id': _uuid.v4()};
    try {
      await rpc('clock_action', params);
    } on TimeoutException {
      await rpc('clock_action', params);
    } on http.ClientException {
      await rpc('clock_action', params);
    }
  }

  Future<void> correctShift({
    Shift? original,
    required DateTime start,
    required DateTime end,
    required List<WorkBreak> breaks,
    required String reason,
  }) async {
    await rpc('correct_shift', {
      'p_shift_id': original?.id,
      'p_started_at': start.toUtc().toIso8601String(),
      'p_ended_at': end.toUtc().toIso8601String(),
      'p_breaks': breaks.map((b) => b.toJson()).toList(),
      'p_reason': reason,
      'p_revision': original?.revision,
    });
  }

  Future<void> deleteShift(Shift shift, String reason) async {
    await rpc('delete_shift', {
      'p_shift_id': shift.id,
      'p_revision': shift.revision,
      'p_reason': reason,
    });
  }

  Future<List<Json>> editHistory(String id) async => jsonList(
    await client
        .from('time_edits')
        .select()
        .eq('shift_id', id)
        .order('created_at', ascending: false),
  );
  Future<Json> people([String query = '']) =>
      mapRpc('people', {'p_query': query});
  Future<void> friendAction(String action, String other) async {
    await rpc('friend_action', {'p_action': action, 'p_other': other});
  }

  Future<Json> groups() => mapRpc('my_groups');
  Future<String> createGroup(String name, String description) async =>
      await rpc('create_group', {'p_name': name, 'p_description': description})
          as String;
  Future<void> groupAction(
    String id,
    String action, [
    String value = '',
  ]) async {
    await rpc('group_action', {
      'p_group': id,
      'p_action': action,
      'p_value': value,
    });
  }

  Future<void> invite(String id, String friend) async {
    await rpc('invite_friend', {'p_group': id, 'p_friend': friend});
  }

  Future<void> respondInvitation(String id, bool accept) async {
    await rpc('respond_invitation', {'p_invitation': id, 'p_accept': accept});
  }

  Future<Json> groupDetail(String id, {Json? before, int offset = 0}) =>
      mapRpc('group_detail', {
        'p_group': id,
        'p_member_offset': offset,
        'p_before': before?['created_at'],
        'p_before_id': before?['id'],
      });
  Future<void> sendMessage(String id, String body, String requestId) async {
    await rpc('send_message', {
      'p_group': id,
      'p_body': body,
      'p_request_id': requestId,
    });
  }

  Future<void> report(
    String person,
    String reason,
    String details, {
    String? group,
    String? message,
  }) async {
    await rpc('report_content', {
      'p_reported': person,
      'p_group': group,
      'p_message': message,
      'p_reason': reason,
      'p_details': details,
    });
  }

  Future<Json> votes(String group) => mapRpc('group_votes', {'p_group': group});
  Future<void> startVote(String group, String person, String reason) async {
    await rpc('start_removal_vote', {
      'p_group': group,
      'p_target': person,
      'p_reason': reason,
    });
  }

  Future<void> vote(String id, bool yes) async {
    await rpc('cast_ballot', {'p_vote': id, 'p_yes': yes});
  }

  Future<void> deleteAccount() async {
    await rpc('delete_my_account', {'p_confirmation': 'DELETE'});
    await client.auth.signOut(scope: SignOutScope.local);
  }

  Future<bool> googleAvailable() async {
    final response = await http
        .get(
          Uri.parse('$url/auth/v1/settings'),
          headers: {'apikey': publishableKey},
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) return false;
    return (jsonDecode(response.body) as Json)['external']?['google'] == true;
  }

  Future<void> googleSignIn() async {
    await client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: redirectUrl,
    );
  }
}

String userMessage(Object error) {
  if (error is AuthException) return error.message;
  if (error is PostgrestException) {
    if (error.code == 'P0001' || error.code == '42501') return error.message;
    if (error.code == '23505')
      return 'That item already exists. Refresh and try again.';
    return 'We couldn’t save this change. Refresh and try again.';
  }
  if (error is TimeoutException || error is http.ClientException)
    return 'Connection interrupted. Check your internet and refresh before trying again.';
  return 'Something went wrong. Please try again.';
}
