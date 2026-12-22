import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/models.dart';
import '../core/providers.dart';
import '../core/theme.dart';
import '../widgets/common.dart';

class RecordsScreen extends ConsumerStatefulWidget {
  const RecordsScreen({super.key});
  @override
  ConsumerState<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends ConsumerState<RecordsScreen> {
  DateTime _month = DateTime.now();
  Future<void> _edit(Profile profile, [Shift? shift]) async {
    await showDialog<void>(
      context: context,
      builder: (_) => ShiftEditor(profile: profile, original: shift),
    );
    if (mounted) refreshTime(ref);
  }

  Future<void> _export(DashboardData data) async {
    final box = context.findRenderObject() as RenderBox?;
    await perform(context, () async {
      await SharePlus.instance.share(
        ShareParams(
          title: 'My HourLink DTR',
          files: [
            XFile.fromData(utf8.encode(recordsCsv(data)), mimeType: 'text/csv'),
          ],
          fileNameOverrides: ['HourLink-DTR-${monthKey(_month)}.csv'],
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = recordsProvider(monthKey(_month));
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
      children: [
        const PageHeading('My time record', 'Every hour, all in one place.'),
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              onPressed: () => setState(
                () => _month = DateTime(_month.year, _month.month - 1),
              ),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Text(
                DateFormat('MMMM yyyy').format(_month),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next month',
              onPressed: () => setState(
                () => _month = DateTime(_month.year, _month.month + 1),
              ),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
            IconButton(
              tooltip: 'Refresh records',
              onPressed: () => ref.invalidate(provider),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ref
            .watch(provider)
            .when(
              loading: () => const LoadingPanel(),
              error: (e, _) =>
                  ErrorPanel(e, retry: () => ref.invalidate(provider)),
              data: (data) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _edit(data.profile),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Add a record'),
                      ),
                      OutlinedButton.icon(
                        onPressed: data.shifts.isEmpty
                            ? null
                            : () => _export(data),
                        icon: const Icon(Icons.ios_share_rounded),
                        label: const Text('Export CSV'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Surface(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.schedule_rounded,
                          color: AppColors.blue,
                          size: 28,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                hoursMinutes(
                                  data.days.fold<int>(
                                    0,
                                    (sum, day) =>
                                        sum + (day['seconds'] as num).toInt(),
                                  ),
                                ),
                                style: const TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'Worked in ${DateFormat('MMMM').format(_month)} · ${data.profile.timezone}',
                                style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (data.shifts.isEmpty)
                    const EmptyPanel(
                      icon: Icons.calendar_today_outlined,
                      title: 'A clear calendar',
                      message: 'Clock in from Today, or add a missed record with a correction reason.',
                    )
                  else
                    Surface(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 8,
                      ),
                      child: Column(
                        children: [
                          for (final shift in data.shifts)
                            ShiftTile(
                              shift: shift,
                              profile: data.profile,
                              onTap: () => _edit(data.profile, shift),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),
                  const Text(
                    'Times are self-reported. Corrections are marked and keep an edit history.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class ShiftTile extends StatelessWidget {
  const ShiftTile({
    super.key,
    required this.shift,
    required this.profile,
    required this.onTap,
  });
  final Shift shift;
  final Profile profile;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(vertical: 8),
    onTap: onTap,
    leading: Container(
      width: 46,
      height: 50,
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            DateFormat('dd').format(profile.local(shift.start)),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
          ),
          Text(
            DateFormat('MMM').format(profile.local(shift.start)).toUpperCase(),
            style: const TextStyle(
              fontSize: 9,
              color: AppColors.muted,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    ),
    title: Text(
      '${formatTime(shift.start, profile)} – ${shift.end == null ? 'Active' : formatTime(shift.end!, profile)}',
      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
    ),
    subtitle: Text(
      '${shift.breaks.length} ${shift.breaks.length == 1 ? 'break' : 'breaks'}${shift.edited ? ' · Edited' : ''}',
      style: const TextStyle(fontSize: 12, color: AppColors.muted),
    ),
    trailing: Text(
      hoursMinutes(shift.seconds),
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
    ),
  );
}

class ShiftEditor extends ConsumerStatefulWidget {
  const ShiftEditor({super.key, required this.profile, this.original});
  final Profile profile;
  final Shift? original;
  @override
  ConsumerState<ShiftEditor> createState() => _ShiftEditorState();
}

class _ShiftEditorState extends ConsumerState<ShiftEditor> {
  late DateTime _start, _end;
  late List<WorkBreak> _breaks;
  final _reason = TextEditingController();
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _start = widget.original?.start ?? now.subtract(const Duration(hours: 8));
    _end = widget.original?.end ?? now;
    _breaks = [...?widget.original?.breaks]
        .map((b) => WorkBreak(start: b.start, end: b.end ?? now))
        .toList();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<DateTime?> _pick(DateTime current) async {
    final local = widget.profile.local(current);
    final today = widget.profile.local(DateTime.now());
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime(local.year, local.month, local.day),
      firstDate: DateTime(2020),
      lastDate: DateTime(today.year, today.month, today.day),
    );
    if (day == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: local.hour, minute: local.minute),
    );
    if (time == null) return null;
    return tz.TZDateTime(
      tz.getLocation(widget.profile.timezone),
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    ).toUtc();
  }

  Future<void> _save() async {
    if (_reason.text.trim().length < 3) {
      showMessage(context, 'Add a short reason for this correction.');
      return;
    }
    setState(() => _busy = true);
    final ok = await perform(
      context,
      () => ref
          .read(repositoryProvider)
          .correctShift(
            original: widget.original,
            start: _start,
            end: _end,
            breaks: _breaks,
            reason: _reason.text.trim(),
          ),
      success: 'Time record saved.',
    );
    if (mounted) {
      if (ok)
        Navigator.pop(context);
      else
        setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final reason = await askText(
      context,
      title: 'Why delete this record?',
      hint: 'A short reason is saved in edit history.',
      label: 'Delete',
      maxLength: 500,
    );
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    final ok = await perform(
      context,
      () => ref.read(repositoryProvider).deleteShift(widget.original!, reason),
      success: 'Record deleted.',
    );
    if (mounted) {
      if (ok)
        Navigator.pop(context);
      else
        setState(() => _busy = false);
    }
  }

  Future<void> _history() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit history'),
        content: SizedBox(
          width: 480,
          child: FutureBuilder<List<Json>>(
            future: ref
                .read(repositoryProvider)
                .editHistory(widget.original!.id),
            builder: (context, snapshot) {
              if (snapshot.hasError)
                return const Text(
                  'Couldn’t load edit history. Please try again.',
                );
              if (!snapshot.hasData) return const LoadingPanel();
              if (snapshot.data!.isEmpty)
                return const Text('This record has no corrections.');
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final edit in snapshot.data!)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(edit['reason'] as String),
                        subtitle: Text(
                          DateFormat('MMM d, yyyy · h:mm a').format(
                            widget.profile.local(
                              DateTime.parse(edit['created_at'] as String),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _timeButton(
    String label,
    DateTime value,
    ValueChanged<DateTime> update,
  ) => OutlinedButton(
    onPressed: _busy
        ? null
        : () async {
            final next = await _pick(value);
            if (next != null && mounted) setState(() => update(next));
          },
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: AppColors.muted, fontSize: 11),
          ),
          const SizedBox(height: 5),
          Text(
            DateFormat('MMM d · h:mm a').format(widget.profile.local(value)),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.original == null ? 'Add a time record' : 'Correct your record',
    ),
    content: SizedBox(
      width: 540,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Times shown in ${widget.profile.timezone}.',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _timeButton('CLOCK IN', _start, (v) => _start = v),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _timeButton('CLOCK OUT', _end, (v) => _end = v),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Unpaid breaks',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () => setState(
                          () => _breaks.add(
                            WorkBreak(
                              start: _start.add(const Duration(hours: 4)),
                              end: _start.add(const Duration(hours: 5)),
                            ),
                          ),
                        ),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add'),
                ),
              ],
            ),
            for (var i = 0; i < _breaks.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: _timeButton(
                        'START',
                        _breaks[i].start,
                        (v) => _breaks[i] = WorkBreak(
                          start: v,
                          end: _breaks[i].end,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _timeButton(
                        'END',
                        _breaks[i].end!,
                        (v) => _breaks[i] = WorkBreak(
                          start: _breaks[i].start,
                          end: v,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove break',
                      onPressed: _busy
                          ? null
                          : () => setState(() => _breaks.removeAt(i)),
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            TextField(
              controller: _reason,
              minLines: 2,
              maxLines: 4,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Reason for correction',
                hintText: 'For example, I forgot to clock out.',
              ),
            ),
            if (widget.original != null)
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: _history,
                    icon: const Icon(Icons.history, size: 18),
                    label: const Text('Edit history'),
                  ),
                  if (!widget.original!.isActive)
                    TextButton.icon(
                      onPressed: _busy ? null : _delete,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Delete record'),
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _busy ? null : _save,
        child: Text(_busy ? 'Saving…' : 'Save record'),
      ),
    ],
  );
}
