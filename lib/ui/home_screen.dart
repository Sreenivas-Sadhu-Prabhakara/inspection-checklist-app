import 'package:flutter/material.dart';

import '../data/register_store.dart';
import '../domain/dates.dart';
import '../domain/inspection.dart';
import '../domain/register.dart';
import '../domain/summary.dart';
import '../domain/template.dart';
import 'app_scope.dart';
import 'inspection_screen.dart';
import 'run_screen.dart';
import 'settings_screen.dart';
import 'templates_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// The register, newest inspection first, with everything that is wrong with
/// it at the top.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final chain = store.verify();
    final draft = register.draft;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Inspections'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Checklists',
            icon: const Icon(Icons.checklist_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const TemplatesScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: <Widget>[
            if (store.loadProblem != null) ...<Widget>[
              AlertBox(
                title: 'The stored register would not open',
                text: store.loadProblem!,
              ),
              const SizedBox(height: 12),
            ],
            if (store.saveProblem != null) ...<Widget>[
              AlertBox(
                title: 'This device is not storing anything',
                text: store.saveProblem!,
              ),
              const SizedBox(height: 12),
            ],
            if (!store.isPersistent) ...<Widget>[
              const AlertBox(
                title: 'Nothing can be saved on this device',
                text:
                    'The device gave the app no storage, so inspections filed '
                    'now exist only while the app is open. Do not rely on this '
                    'session as a record.',
              ),
              const SizedBox(height: 12),
            ],
            _ChainCard(chain: chain),
            if (draft != null) ...<Widget>[
              const SizedBox(height: 12),
              _DraftCard(draft: draft),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _startRun(context, store),
              icon: const Icon(Icons.play_arrow_outlined),
              label: const Text('Start an inspection'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const TemplatesScreen(),
                ),
              ),
              icon: const Icon(Icons.checklist_outlined),
              label: Text(
                register.templates.isEmpty
                    ? 'Write your first checklist'
                    : 'Checklists (${register.templates.length})',
              ),
            ),
            ScreenSection(
              title: 'Filed inspections (${register.inspections.length})',
              child: register.inspections.isEmpty
                  ? Text(
                      'Nothing filed yet. A filed inspection is never edited '
                      'or deleted: a correction is a new entry that names the '
                      'one it replaces, and both stay here.',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    )
                  : Column(
                      children: <Widget>[
                        for (final entry in register.newestFirst)
                          _InspectionRow(entry: entry, register: register),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startRun(BuildContext context, RegisterStore store) async {
    final register = store.register;
    if (register.draft != null) {
      final resume = await confirm(
        context,
        title: 'A run is already open',
        message:
            'There is an inspection in progress that has not been filed. '
            'Open it, or discard it and start a new one?',
        confirmLabel: 'Open it',
      );
      if (!context.mounted) return;
      if (resume) {
        await Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const RunScreen()));
        return;
      }
      await store.discardDraft();
      if (!context.mounted) return;
    }

    if (register.templates.isEmpty) {
      await showNotice(
        context,
        title: 'No checklist yet',
        message:
            'An inspection runs against a checklist, and this app ships none: '
            'the items come from your own procedure, the equipment manual or '
            'the client specification. Write one under Checklists first.',
      );
      return;
    }

    final chosen = await showModalBottomSheet<ChecklistTemplate>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: <Widget>[
            const ListTile(
              title: Text('Which checklist?'),
              subtitle: Text(
                'The run takes a copy of the checklist as it stands now. '
                'Editing it later will not change this inspection.',
              ),
            ),
            const Divider(),
            for (final template in store.register.templates)
              ListTile(
                title: Text(template.versionedTitle),
                subtitle: Text('${template.itemCount} item(s)'),
                onTap: () => Navigator.of(sheetContext).pop(template),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !context.mounted) return;
    await store.startDraft(chosen);
    if (!context.mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const RunScreen()));
  }
}

class _ChainCard extends StatelessWidget {
  const _ChainCard({required this.chain});

  final ChainVerification chain;

  @override
  Widget build(BuildContext context) {
    if (chain.needsAttention) {
      return AlertBox(
        title: chain.status == ChainStatus.broken
            ? 'The register does not verify'
            : 'The register cannot be verified by this version',
        text: chain.headline,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: <Widget>[
            Icon(Icons.link, color: scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                chain.headline,
                style: TextStyle(color: scheme.onSurfaceVariant, height: 1.3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DraftCard extends StatelessWidget {
  const _DraftCard({required this.draft});

  final InspectionDraft draft;

  @override
  Widget build(BuildContext context) {
    final summary = InspectionSummary.of(
      draft.template,
      draft.orderedResponses,
    );
    return Card(
      child: InkWell(
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const RunScreen())),
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'RUN IN PROGRESS - NOT FILED',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(color: AppTheme.warningInk),
              ),
              const SizedBox(height: 4),
              Text(draft.template.versionedTitle),
              Text(
                draft.siteLabel.isEmpty ? 'no site named yet' : draft.siteLabel,
              ),
              const SizedBox(height: 4),
              Text(summary.countsLine),
              const SizedBox(height: 4),
              Text(
                'Kept on this device so it is not lost, but it is not in the '
                'register and not evidence until it is filed.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.3,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InspectionRow extends StatelessWidget {
  const _InspectionRow({required this.entry, required this.register});

  final Inspection entry;
  final Register register;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final summary = InspectionSummary.of(entry.template, entry.responses);
    final superseded = register.isSuperseded(entry.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => InspectionScreen(entryId: entry.id),
          ),
        ),
        title: Text(
          entry.siteLabel.isEmpty ? 'unnamed' : entry.siteLabel,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SizedBox(height: 4),
            Text(
              '${summary.stamp} - ${summary.countsLine}',
              style: TextStyle(
                color: AppTheme.verdictInk(summary.verdict, scheme),
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${entry.template.versionedTitle}\n'
              'inspected ${entry.inspectionDate.label}, '
              'recorded ${stampLabel(entry.recordedAt)}',
              style: TextStyle(color: scheme.onSurfaceVariant, height: 1.3),
            ),
            if (superseded)
              Text(
                'SUPERSEDED by a later correction',
                style: TextStyle(
                  color: AppTheme.warningInk,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (entry.isCorrection)
              Text(
                'Correction of an earlier entry',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}
