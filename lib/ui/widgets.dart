import 'package:flutter/material.dart';

import '../domain/summary.dart';
import 'theme.dart';

/// A loud box. Used for anything a person must not scroll past: a damaged
/// register, a device that will not store, a broken chain.
class AlertBox extends StatelessWidget {
  const AlertBox({
    required this.text,
    this.level = FindingLevel.severe,
    this.title,
    super.key,
  });

  final String text;
  final FindingLevel level;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = AppTheme.findingInk(level, scheme);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: ink, width: 1.5),
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (title != null) ...<Widget>[
            Text(
              title!,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(color: ink),
            ),
            const SizedBox(height: 6),
          ],
          Text(text, style: TextStyle(color: ink, height: 1.35)),
        ],
      ),
    );
  }
}

/// The coverage stamp and the counts behind it, together, always.
///
/// There is no variant of this widget that shows the stamp without the counts:
/// "COMPLETE" on its own is the sentence this app exists to prevent.
class CoverageCard extends StatelessWidget {
  const CoverageCard({required this.summary, this.footnote, super.key});

  final InspectionSummary summary;
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = AppTheme.verdictInk(summary.verdict, scheme);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: ink, width: 1.5),
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            summary.stamp,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(color: ink),
          ),
          const SizedBox(height: 4),
          Text(summary.countsLine, style: TextStyle(color: ink, height: 1.35)),
          if (footnote != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              footnote!,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The findings on a record, loudest first, in the same words the printed
/// report uses.
class FindingsList extends StatelessWidget {
  const FindingsList({required this.findings, super.key});

  final List<Finding> findings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (findings.isEmpty) {
      return Text(
        'Nothing to flag about how this inspection was recorded. That is a '
        'statement about the record, not about the thing inspected.',
        style: TextStyle(color: scheme.onSurfaceVariant, height: 1.35),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final finding in findings)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: RichText(
              text: TextSpan(
                style: DefaultTextStyle.of(
                  context,
                ).style.copyWith(height: 1.35),
                children: <TextSpan>[
                  TextSpan(
                    text: '${finding.levelLabel}: ',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppTheme.findingInk(finding.level, scheme),
                    ),
                  ),
                  TextSpan(
                    text: finding.text,
                    style: TextStyle(
                      color: AppTheme.findingInk(finding.level, scheme),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A heading inside a scrolling screen.
class ScreenSection extends StatelessWidget {
  const ScreenSection({required this.title, required this.child, super.key});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: 20),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        child,
      ],
    );
  }
}

/// Shows a message that must be read, not a snack bar that vanishes.
Future<void> showNotice(
  BuildContext context, {
  required String title,
  required String message,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(child: Text(message)),
      actions: <Widget>[
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

/// Asks before something that cannot be taken back.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(child: Text(message)),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return answer ?? false;
}
