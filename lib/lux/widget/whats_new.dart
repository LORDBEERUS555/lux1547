import 'dart:async';

import 'package:e1547/lux/lux.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v5.6: shows the "What's New" dialog once, on the
/// first launch after an update. The gate sits inside the
/// onboarding gate in the app tree, so it can only ever appear
/// after onboarding — never on a fresh install's first run.
/// The seen version is recorded *before* the dialog opens, so
/// even a killed app never gets nagged twice.
class WhatsNewGate extends StatefulWidget {
  const WhatsNewGate({super.key, required this.child});

  final Widget child;

  @override
  State<WhatsNewGate> createState() => _WhatsNewGateState();
}

class _WhatsNewGateState extends State<WhatsNewGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_maybeShow());
    });
  }

  Future<void> _maybeShow() async {
    final settings = context.read<Settings>();
    final current = AppInfo.instance.version;
    final lastSeen = settings.lastSeenVersion.value;
    if (lastSeen == current) return;
    settings.lastSeenVersion.value = current;
    if (!shouldShowWhatsNew(lastSeen, current)) return;
    final entries = whatsNewEntriesSince(lastSeen);
    if (entries.isEmpty || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => _WhatsNewDialog(entries: entries),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _WhatsNewDialog extends StatelessWidget {
  const _WhatsNewDialog({required this.entries});

  final List<WhatsNewEntry> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text("What's New"),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final entry in entries) ...[
              Text(entry.title, style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              for (final point in entry.points)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('•  '),
                      Expanded(child: Text(point)),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
            ],
            const Divider(),
            const SizedBox(height: 8),
            Text('Credits', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            for (final credit in whatsNewCredits)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(credit, style: theme.textTheme.bodySmall),
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Got it'),
        ),
      ],
    );
  }
}
