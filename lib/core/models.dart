import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;

typedef Json = Map<String, dynamic>;
List<Json> jsonList(Object? value) => (value as List? ?? [])
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();

class Profile {
  const Profile({
    required this.id,
    required this.name,
    required this.username,
    required this.timezone,
    required this.targetHours,
  });
  factory Profile.fromJson(Json json) => Profile(
    id: json['id'] as String,
    name: json['display_name'] as String? ?? 'Friend',
    username: json['username'] as String?,
    timezone: json['timezone'] as String? ?? 'Asia/Manila',
    targetHours: (json['target_hours'] as num?)?.toInt() ?? 600,
  );
  final String id, name, timezone;
  final String? username;
  final int targetHours;
  bool get isComplete => username != null;
  DateTime local(DateTime instant) =>
      tz.TZDateTime.from(instant, tz.getLocation(timezone));
}

class WorkBreak {
  const WorkBreak({required this.start, this.end});
  factory WorkBreak.fromJson(Json json) => WorkBreak(
    start: DateTime.parse(json['started_at'] as String),
    end: DateTime.tryParse(json['ended_at'] as String? ?? ''),
  );
  final DateTime start;
  final DateTime? end;
  Json toJson() => {
    'started_at': start.toUtc().toIso8601String(),
    'ended_at': end?.toUtc().toIso8601String(),
  };
}

class Shift {
  const Shift({
    required this.id,
    required this.start,
    required this.end,
    required this.breaks,
    required this.seconds,
    required this.edited,
    required this.revision,
    required this.source,
  });
  factory Shift.fromJson(Json json) => Shift(
    id: json['id'] as String,
    start: DateTime.parse(json['started_at'] as String),
    end: DateTime.tryParse(json['ended_at'] as String? ?? ''),
    breaks: jsonList(json['breaks']).map(WorkBreak.fromJson).toList(),
    seconds: (json['work_seconds'] as num?)?.toInt() ?? 0,
    edited: json['edited'] == true,
    revision: (json['revision'] as num).toInt(),
    source: json['source'] as String? ?? 'clock',
  );
  final String id, source;
  final DateTime start;
  final DateTime? end;
  final List<WorkBreak> breaks;
  final int seconds, revision;
  final bool edited;
  bool get isActive => end == null;
  bool get isOnBreak => isActive && breaks.any((b) => b.end == null);
}

class DashboardData {
  DashboardData({
    required this.profile,
    required this.serverNow,
    required this.receivedAt,
    required this.totals,
    required this.days,
    required this.shifts,
    this.active,
  });
  factory DashboardData.fromJson(Json json) => DashboardData(
    profile: Profile.fromJson(
      Map<String, dynamic>.from(json['profile'] as Map),
    ),
    serverNow: DateTime.parse(json['server_now'] as String),
    receivedAt: DateTime.now(),
    totals: (json['totals'] as Map).map(
      (key, value) => MapEntry(key as String, (value as num).toInt()),
    ),
    days: jsonList(json['days']),
    shifts: jsonList(json['shifts']).map(Shift.fromJson).toList(),
    active: json['active_shift'] == null
        ? null
        : Shift.fromJson(
            Map<String, dynamic>.from(json['active_shift'] as Map),
          ),
  );
  final Profile profile;
  final DateTime serverNow, receivedAt;
  final Map<String, int> totals;
  final List<Json> days;
  final List<Shift> shifts;
  final Shift? active;
  DateTime estimatedServerTime(DateTime now) =>
      serverNow.add(now.difference(receivedAt));
  int liveSeconds(DateTime now) =>
      (active?.seconds ?? 0) +
      (active != null && !active!.isOnBreak
          ? now.difference(receivedAt).inSeconds.clamp(0, 3600)
          : 0);
}

String hoursMinutes(int seconds) {
  final minutes = seconds.clamp(0, 999999999) ~/ 60;
  return '${minutes ~/ 60}h ${(minutes % 60).toString().padLeft(2, '0')}m';
}

String clockDuration(int seconds) {
  final safe = seconds.clamp(0, 999999999);
  return '${(safe ~/ 3600).toString().padLeft(2, '0')}:${((safe ~/ 60) % 60).toString().padLeft(2, '0')}:${(safe % 60).toString().padLeft(2, '0')}';
}

String initials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'H';
  return (parts.first.substring(0, 1) +
          (parts.length > 1 ? parts.last.substring(0, 1) : ''))
      .toUpperCase();
}

String formatTime(DateTime value, Profile profile) =>
    DateFormat('h:mm a').format(profile.local(value));
String monthKey(DateTime value) => DateFormat('yyyy-MM').format(value);
String recordsCsv(DashboardData data) {
  String escape(String s) => '"${s.replaceAll('"', '""')}"';
  final rows = <List<String>>[
    [
      'Date',
      'Clock in',
      'Clock out',
      'Net hours',
      'Breaks',
      'Edited',
      'Time zone',
    ],
    ...data.shifts.map(
      (s) => [
        DateFormat('yyyy-MM-dd').format(data.profile.local(s.start)),
        DateFormat('yyyy-MM-dd HH:mm:ss').format(data.profile.local(s.start)),
        s.end == null
            ? 'Active'
            : DateFormat('yyyy-MM-dd HH:mm:ss')
                  .format(data.profile.local(s.end!)),
        (s.seconds / 3600).toStringAsFixed(4),
        s.breaks.length.toString(),
        s.edited ? 'Yes' : 'No',
        data.profile.timezone,
      ],
    ),
  ];
  return rows.map((r) => r.map(escape).join(',')).join('\r\n');
}
