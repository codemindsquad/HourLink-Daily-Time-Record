import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../widgets/common.dart';

Future<void> reportPerson(
  BuildContext context,
  WidgetRef ref,
  String id, {
  String? group,
  String? message,
}) async {
  final details = TextEditingController();
  var reason = 'harassment';
  final submitted = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Report a concern'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Your report is sent privately to the HourLink operator for review. For immediate distance, you can also block this person.',
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                initialValue: reason,
                decoration: const InputDecoration(labelText: 'Reason'),
                items: const [
                  DropdownMenuItem(
                    value: 'harassment',
                    child: Text('Harassment or threats'),
                  ),
                  DropdownMenuItem(value: 'spam', child: Text('Spam')),
                  DropdownMenuItem(
                    value: 'inappropriate',
                    child: Text('Inappropriate content'),
                  ),
                  DropdownMenuItem(
                    value: 'other',
                    child: Text('Something else'),
                  ),
                ],
                onChanged: (v) => setState(() => reason = v!),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: details,
                maxLines: 3,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'Additional details (optional)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send report'),
          ),
        ],
      ),
    ),
  );
  if (submitted == true && context.mounted)
    await perform(
      context,
      () => ref
          .read(repositoryProvider)
          .report(
            id,
            reason,
            details.text.trim(),
            group: group,
            message: message,
          ),
      success: 'Report received. Thank you for letting us know.',
    );
  details.dispose();
}
