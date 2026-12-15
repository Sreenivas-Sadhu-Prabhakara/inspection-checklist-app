import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/handover.dart';
import '../domain/dates.dart';
import '../domain/inspection.dart';
import '../domain/register.dart';
import '../domain/report_document.dart';
import '../domain/summary.dart';
import 'app_scope.dart';
import 'run_screen.dart';
import 'signature_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// One filed inspection, exactly as it was filed.
///
/// Nothing on this screen edits anything. A mistake is corrected by filing a
/// new inspection that names this one, and both stay in the register.
class InspectionScreen extends StatelessWidget {
  const InspectionScreen({required this.entryId, super.key});

  final String entryId;

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final entry = register.inspectionById(entryId);

    if (entry == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Inspection')),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: AlertBox(
            title: 'That inspection is not in this register',
            text:
                'The entry could not be found on this device. If it was there '
                'before, the stored register has changed - verify the chain '
                'from Settings before filing anything else.',
          ),
        ),
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final summary = InspectionSummary.of(entry.template, entry.responses);
    final findings = findingsFor(entry);
    final superseder = register.supersederOf(entry.id);
    final serial = register.serialOf(entry.id);

    return Scaffold(
      appBar: AppBar(title: Text(entry.inspectionDate.label)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: <Widget>[
            CoverageCard(summary: summary),
            if (superseder != null) ...<Widget>[
              const SizedBox(height: 12),
              AlertBox(
                level: FindingLevel.warning,
                title: 'SUPERSEDED',
                text:
                    'A later inspection filed '
                    '${stampLabel(superseder.recordedAt)} replaces this one. '
                    'Reason given: '
                    '${superseder.supersedeReason.isEmpty ? 'none' : superseder.supersedeReason}. '
                    'This entry is kept because the register is append-only.',
              ),
            ],
            const SizedBox(height: 16),
            Text(
              entry.siteLabel,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Checklist: ${entry.template.versionedTitle}'
              '${entry.template.reference.isEmpty ? '' : ' (ref ${entry.template.reference})'}\n'
              'Inspection date (asserted): ${entry.inspectionDate.label}\n'
              'Recorded (device clock): ${stampLabel(entry.recordedAt)}\n'
              'Inspected by: ${entry.inspectorName.isEmpty ? 'not stated' : entry.inspectorName}'
              '${entry.inspectorRole.isEmpty ? '' : ' (${entry.inspectorRole})'}\n'
              'Entry $serial of ${register.inspections.length}, '
              'sha256 ${shortHead(entry.entryHash)}',
              style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 8),
            Text(
              'This entry carries its own copy of the checklist as it stood '
              'when it was run, so later edits to the checklist do not change '
              'what this report shows.',
              style: TextStyle(
                fontSize: 13,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
            ScreenSection(
              title: 'Findings on this record',
              child: FindingsList(findings: findings),
            ),
            if (summary.unanswered > 0)
              ScreenSection(
                title: 'Items nobody answered',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    for (final itemId in summary.unansweredItemIds)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          entry.template.itemById(itemId)?.label ?? itemId,
                          style: const TextStyle(color: AppTheme.severeInk),
                        ),
                      ),
                  ],
                ),
              ),
            for (final section in entry.template.sections)
              ScreenSection(
                title: section.title,
                child: Column(
                  children: <Widget>[
                    for (final item in section.items)
                      _AnsweredItem(
                        label: item.ref.isEmpty
                            ? item.text
                            : '${item.ref}  ${item.text}',
                        response: entry.responseFor(item.id),
                      ),
                  ],
                ),
              ),
            if (entry.notes.isNotEmpty)
              ScreenSection(
                title: 'Notes',
                child: Text(entry.notes, style: const TextStyle(height: 1.35)),
              ),
            ScreenSection(
              title: 'Signature',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (entry.signature == null)
                    Text(
                      'Nobody signed this inspection on the device.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    )
                  else ...<Widget>[
                    SignatureView(signature: entry.signature!),
                    const SizedBox(height: 8),
                    Text(
                      'Signed by (typed in, not verified): '
                      '${entry.signature!.signerName}\n'
                      'Role (typed in, not verified): '
                      '${entry.signature!.signerRole.isEmpty ? 'not stated' : entry.signature!.signerRole}\n'
                      'Signed at (device clock): '
                      '${stampLabel(entry.signature!.signedAt)}',
                      style: const TextStyle(height: 1.35),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      signatureCaveat,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.3,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => _handOverReport(context),
              icon: const Icon(Icons.print_outlined),
              label: const Text('Report for the client (print to PDF)'),
            ),
            const SizedBox(height: 6),
            Text(
              'The app writes one self-contained HTML page laid out for A4, '
              'with the photographs and the signature inside it. Open it and '
              'use your browser\'s Print, then choose Save as PDF. There is no '
              'PDF library in this app and no network call anywhere in it.',
              style: TextStyle(
                fontSize: 13,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: superseder != null
                  ? null
                  : () => _startCorrection(context),
              icon: const Icon(Icons.edit_note_outlined),
              label: Text(
                superseder != null
                    ? 'Already superseded'
                    : 'File a correction that supersedes this',
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'There is no edit and no delete. A correction is a new '
              'inspection, run against the same checklist version, that names '
              'this entry and says what was wrong. Both stay in the register '
              'and both print.',
              style: TextStyle(
                fontSize: 13,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handOverReport(BuildContext context) async {
    final store = RegisterScope.read(context);
    final entry = store.register.inspectionById(entryId);
    if (entry == null) return;
    final html = reportHtml(entry, store.register, printedAt: DateTime.now());
    // The file name carries no site, client or person - only the entry's own
    // hash, which identifies it inside this register and nowhere else.
    final result = await handOver(
      text: html,
      fileName: 'inspection-report-${shortHead(entry.entryHash)}.html',
      mimeType: 'text/html',
      subject: 'Inspection report ${entry.inspectionDate.iso}',
      clipboardAdvice:
          'Paste it into a text editor, save it with a .html ending, open '
          'that file in a browser, and print it.',
    );
    if (!context.mounted) return;
    await showNotice(context, title: 'Report', message: result.message);
  }

  Future<void> _startCorrection(BuildContext context) async {
    final store = RegisterScope.read(context);
    final entry = store.register.inspectionById(entryId);
    if (entry == null) return;
    if (store.register.draft != null) {
      final go = await confirm(
        context,
        title: 'Another run is open',
        message:
            'An inspection in progress has not been filed yet. Starting a '
            'correction discards it. Carry on?',
        confirmLabel: 'Discard it and correct',
      );
      if (!go || !context.mounted) return;
    }
    // The correction runs against the same checklist version as the entry it
    // replaces, so the two reports can be read side by side.
    await store.startDraft(entry.template, supersedesId: entry.id);
    if (!context.mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const RunScreen()));
  }
}

class _AnsweredItem extends StatelessWidget {
  const _AnsweredItem({required this.label, required this.response});

  final String label;
  final ItemResponse? response;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final answered = response?.isAnswered ?? false;
    final ink = !answered
        ? AppTheme.severeInk
        : response!.isFail
        ? AppTheme.severeInk
        : response!.isNotApplicable
        ? AppTheme.warningInk
        : AppTheme.goodInk;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              response?.resultLabel ?? 'NOT ANSWERED',
              style: TextStyle(fontWeight: FontWeight.w700, color: ink),
            ),
            if ((response?.remark ?? '').isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(response!.remark, style: const TextStyle(height: 1.35)),
            ],
            if (response != null && response!.isUnexplainedNotApplicable)
              const Text(
                'NO REASON GIVEN',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppTheme.severeInk,
                ),
              ),
            if ((response?.photos.isNotEmpty ?? false)) ...<Widget>[
              const SizedBox(height: 8),
              SizedBox(
                height: 110,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: <Widget>[
                    for (final photo in response!.photos)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ClipRRect(
                          borderRadius: const BorderRadius.all(
                            Radius.circular(8),
                          ),
                          child: Image.memory(
                            base64Decode(photo.bytesBase64),
                            height: 110,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stack) => Container(
                              width: 110,
                              height: 110,
                              color: scheme.surfaceContainerHighest,
                              alignment: Alignment.center,
                              child: const Text(
                                'image\nunreadable',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppTheme.severeInk),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
