import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/providers.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import 'records.dart';

class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key, required this.onRecords});
  final VoidCallback onRecords;
  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> {
  Timer? _timer;
  bool _busy = false;
  DateTime _now = DateTime.now();
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _clock(String action) async {
    setState(() => _busy = true);
    await perform(
      context,
      () => ref.read(repositoryProvider).clockAction(action),
    );
    refreshTime(ref);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () async {
      ref.invalidate(dashboardProvider);
      await ref.read(dashboardProvider.future);
    },
    child: ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
      children: [
        ref
            .watch(dashboardProvider)
            .when(
              data: (data) => TodayContent(
                data: data,
                now: _now,
                busy: _busy,
                onAction: _clock,
                onRecords: widget.onRecords,
              ),
              loading: () => const LoadingPanel(),
              error: (e, _) =>
                  ErrorPanel(e, retry: () => ref.invalidate(dashboardProvider)),
            ),
      ],
    ),
  );
}

class TodayContent extends StatelessWidget {
  const TodayContent({
    super.key,
    required this.data,
    required this.now,
    required this.busy,
    required this.onAction,
    required this.onRecords,
  });
  final DashboardData data;
  final DateTime now;
  final bool busy;
  final ValueChanged<String> onAction;
  final VoidCallback onRecords;
  @override
  Widget build(BuildContext context) {
    final local = data.profile.local(data.estimatedServerTime(now));
    final active = data.active;
    final progress =
        ((data.totals['all'] ?? 0) / (data.profile.targetHours * 3600)).clamp(
          0.0,
          1.0,
        );
    final recent = data.days
        .where(
          (d) =>
              DateTime.parse(d['date'] as String)
                  .isBefore(DateTime(local.year, local.month, local.day + 1)),
        )
        .toList();
    final bars = recent
        .skip((recent.length - 7).clamp(0, recent.length))
        .toList();
    final greeting = local.hour < 12
        ? 'Good morning'
        : local.hour < 18
        ? 'Good afternoon'
        : 'Good evening';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeading(
          '$greeting, ${data.profile.name.split(' ').first}.',
          DateFormat('EEEE, MMMM d').format(local),
        ),
        Container(
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: AppColors.blue,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: active == null
                          ? Colors.white60
                          : active.isOnBreak
                          ? const Color(0xFFFFD38A)
                          : const Color(0xFF83ECC8),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Text(
                    active == null
                        ? 'READY WHEN YOU ARE'
                        : active.isOnBreak
                        ? 'TAKING A BREATHER'
                        : 'YOUR DAY, IN MOTION',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      letterSpacing: 1.7,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  const Icon(
                    Icons.schedule_rounded,
                    color: Colors.white70,
                    size: 25,
                  ),
                ],
              ),
              const SizedBox(height: 24),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  clockDuration(data.liveSeconds(now)),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 64,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -2,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                active == null
                    ? 'Clock in when your workday begins.'
                    : active.isOnBreak
                    ? 'Your break is excluded from worked hours.'
                    : 'Clocked in at ${formatTime(active.start, data.profile)} · Net time worked',
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 28),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.blue,
                    ),
                    onPressed: busy
                        ? null
                        : () => onAction(
                            active == null
                                ? 'clock_in'
                                : active.isOnBreak
                                ? 'end_break'
                                : 'start_break',
                          ),
                    icon: Icon(
                      active == null
                          ? Icons.play_arrow_rounded
                          : active.isOnBreak
                          ? Icons.play_arrow_rounded
                          : Icons.pause_rounded,
                    ),
                    label: Text(
                      busy
                          ? 'Saving…'
                          : active == null
                          ? 'Clock in'
                          : active.isOnBreak
                          ? 'End break'
                          : 'Start break',
                    ),
                  ),
                  if (active != null)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54),
                      ),
                      onPressed: busy ? null : () => onAction('clock_out'),
                      icon: const Icon(Icons.stop_rounded),
                      label: const Text('Clock out'),
                    ),
                ],
              ),
              if (active != null &&
                  local.difference(data.profile.local(active.start)).inHours >=
                      16)
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Text(
                    'Long shift? You can correct a missed clock-out in My DTR.',
                    style: TextStyle(color: Colors.white, height: 1.5),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) => Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final item in [
                ('Today', 'today', Icons.today_rounded),
                ('This week', 'week', Icons.date_range_rounded),
                ('This month', 'month', Icons.calendar_month_rounded),
              ])
                SizedBox(
                  width: (constraints.maxWidth - 24) / 3,
                  child: Surface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(item.$3, color: AppColors.blue, size: 20),
                        const SizedBox(height: 15),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            hoursMinutes(data.totals[item.$2] ?? 0),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.5,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          item.$1,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.flag_outlined, color: AppColors.blue),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Your internship goal',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  StatusPill('${(progress * 100).floor()}%'),
                ],
              ),
              const SizedBox(height: 20),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 9,
                  backgroundColor: AppColors.paleBlue,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 20,
                runSpacing: 8,
                children: [
                  Text(
                    '${hoursMinutes(data.totals['all'] ?? 0)} of ${data.profile.targetHours}h',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${hoursMinutes((data.profile.targetHours * 3600 - (data.totals['all'] ?? 0)).clamp(0, 999999999))} to go',
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Recent activity',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 28),
              SizedBox(
                height: 116,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final day in bars)
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Semantics(
                              label:
                                  '${day['date']}: ${hoursMinutes((day['seconds'] as num).toInt())}',
                              child: Container(
                                height:
                                    8 +
                                    ((day['seconds'] as num) / 28800).clamp(
                                          0,
                                          1,
                                        ) *
                                        70,
                                width: 34,
                                decoration: BoxDecoration(
                                  color: (day['seconds'] as num) > 0
                                      ? AppColors.blue
                                      : AppColors.paleBlue,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              DateFormat(
                                'EEE',
                              ).format(DateTime.parse(day['date'] as String)),
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Your latest records',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(onPressed: onRecords, child: const Text('View all')),
          ],
        ),
        const SizedBox(height: 10),
        if (data.shifts.isEmpty)
          const EmptyPanel(
            icon: Icons.event_note_outlined,
            title: 'Your story starts here',
            message: 'Your first clock-in will appear here. Each day is another step toward your goal.',
          )
        else
          Surface(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            child: Column(
              children: [
                for (final shift in data.shifts.take(3))
                  ShiftTile(
                    shift: shift,
                    profile: data.profile,
                    onTap: onRecords,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
