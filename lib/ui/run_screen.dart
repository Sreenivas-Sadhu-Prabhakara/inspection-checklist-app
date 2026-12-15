import 'package:flutter/material.dart';

import '../data/register_store.dart';
import '../domain/dates.dart';
import '../domain/inspection.dart';
import '../domain/summary.dart';
import '../domain/template.dart';
import 'app_scope.dart';
import 'inspection_screen.dart';
import 'signature_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Walking a checklist.
///
/// Every item starts as **not answered** and stays that way until somebody
/// taps pass, fail or not applicable. Nothing on this screen, and nothing
/// behind it, turns an untouched item into a pass. The counts at the top are
/// the same counts the printed report carries.
class RunScreen extends StatefulWidget {
  const RunScreen({super.key});

  @override
  State<RunScreen> createState() => _RunScreenState();
}

class _RunScreenState extends State<RunScreen> {
  final TextEditingController _site = TextEditingController();
  final TextEditingController _inspector = TextEditingController();
  final TextEditingController _role = TextEditingController();
  final TextEditingController _notes = TextEditingController();
  final TextEditingController _supersedeReason = TextEditingController();
  InspectionDraft? _draft;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final draft = RegisterScope.read(context).register.draft;
    if (draft == null) return;
    _draft = draft;
    _site.text = draft.siteLabel;
    _inspector.text = draft.inspectorName;
    _role.text = draft.inspectorRole;
    _notes.text = draft.notes;
    _supersedeReason.text = draft.supersedeReason;
  }

  @override
  void dispose() {
    _site.dispose();
    _inspector.dispose();
    _role.dispose();
    _notes.dispose();
    _supersedeReason.dispose();
    super.dispose();
  }

  RegisterStore get _store => RegisterScope.read(context);

  void _pullTextIntoDraft() {
    final draft = _draft;
    if (draft == null) return;
    draft.siteLabel = _site.text;
    draft.inspectorName = _inspector.text;
    draft.inspectorRole = _role.text;
    draft.notes = _notes.text;
    draft.supersedeReason = _supersedeReason.text;
  }

  /// Writes the run in progress to the device. Called when an answer changes,
  /// a photograph is attached, a signature is taken and when the screen is
  /// left - not on every keystroke, which would rewrite the whole document
  /// with every letter.
  Future<void> _persist() async {
    final draft = _draft;
    if (draft == null) return;
    _pullTextIntoDraft();
    await _store.saveDraft(draft);
  }

  Future<void> _setResult(TemplateItem item, ItemResult? result) async {
    final draft = _draft;
    if (draft == null) return;
    final current = draft.responseFor(item.id);
    setState(() {
      draft.setResponse(
        result == null
            ? current.copyWith(clearResult: true)
            : current.copyWith(result: result),
      );
    });
    await _persist();
  }

  Future<void> _setRemark(TemplateItem item, String remark) async {
    final draft = _draft;
    if (draft == null) return;
    draft.setResponse(draft.responseFor(item.id).copyWith(remark: remark));
  }

  Future<void> _addPhoto(TemplateItem item, {required bool fromGallery}) async {
    final draft = _draft;
    if (draft == null) return;
    final result = await CaptureScope.of(
      context,
    ).capture(fromGallery: fromGallery);
    if (!mounted) return;
    final problem = result.problem;
    if (problem != null) {
      await showNotice(
        context,
        title: 'No photograph was attached',
        message: problem,
      );
      return;
    }
    final photo = result.photo;
    if (photo == null) return; // the user backed out
    final current = draft.responseFor(item.id);
    setState(() {
      draft.setResponse(
        current.copyWith(photos: <InspectionPhoto>[...current.photos, photo]),
      );
    });
    await _persist();
  }

  Future<void> _pickDate() async {
    final draft = _draft;
    if (draft == null) return;
    final now = DateTime.now();
    final current = draft.inspectionDate ?? InspectionDate.from(now);
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(current.year, current.month, current.day),
      firstDate: DateTime(now.year - 5),
      // No future date can be chosen, and the save path refuses one anyway.
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: 'Date the inspection was carried out',
    );
    if (picked == null) return;
    setState(() => draft.inspectionDate = InspectionDate.from(picked));
    await _persist();
  }

  Future<void> _takeSignature() async {
    final draft = _draft;
    if (draft == null) return;
    final signature = await Navigator.of(context).push<CapturedSignature>(
      MaterialPageRoute<CapturedSignature>(
        builder: (_) => SignatureScreen(existing: draft.signature),
      ),
    );
    if (signature == null || !mounted) return;
    setState(() => draft.signature = signature);
    await _persist();
  }

  Future<void> _file() async {
    final draft = _draft;
    if (draft == null) return;
    _pullTextIntoDraft();
    final summary = _store.summaryOf(draft);

    if (summary.unanswered > 0) {
      final go = await confirm(
        context,
        title: 'File it INCOMPLETE?',
        message:
            '${summary.unanswered} of ${summary.items} items have not been '
            'answered. They will be filed as NOT ANSWERED - not as passes - '
            'and the report will be stamped INCOMPLETE and list them by name. '
            'Carry on?',
        confirmLabel: 'File it incomplete',
      );
      if (!go || !mounted) return;
    }

    final outcome = await _store.fileInspection(draft);
    if (!mounted) return;
    final refused = outcome.refusedBecause;
    if (refused != null) {
      await showNotice(context, title: 'Not filed', message: refused);
      return;
    }
    final filed = outcome.filed!;
    if (outcome.storageProblem != null) {
      await showNotice(
        context,
        title: 'Filed, but not stored',
        message: outcome.storageProblem!,
      );
      if (!mounted) return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => InspectionScreen(entryId: filed.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    if (draft == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Inspection')),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: AlertBox(
            title: 'No run is open',
            text:
                'There is no inspection in progress. Go back and start one '
                'from a checklist.',
          ),
        ),
      );
    }

    final summary = _store.summaryOf(draft);
    final scheme = Theme.of(context).colorScheme;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _persist();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(draft.template.versionedTitle)),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: <Widget>[
              AlertBox(
                level: FindingLevel.warning,
                title: 'NOT FILED YET',
                text:
                    'This run is kept on the device so it is not lost, but it '
                    'is not in the register, not in the hash chain and not '
                    'evidence until you file it.',
              ),
              const SizedBox(height: 12),
              CoverageCard(
                summary: summary,
                footnote:
                    'An item nobody has answered is counted as NOT ANSWERED. '
                    'It is not a pass and not a not-applicable.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _site,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'What was inspected (site, unit, machine)',
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  'Inspection date: '
                  '${draft.inspectionDate?.label ?? 'not set'}',
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'The filing time comes from the device clock when you file, '
                'and is kept separate from this date.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.3,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _inspector,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Inspected by (typed in, not verified)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _role,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Their role (optional)',
                ),
              ),
              if (draft.supersedesId != null) ...<Widget>[
                const SizedBox(height: 12),
                TextField(
                  controller: _supersedeReason,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'What was wrong with the entry this replaces',
                    helperText:
                        'Both entries stay in the register, so a reader needs '
                        'to know why there are two.',
                    helperMaxLines: 3,
                  ),
                ),
              ],
              for (final section in draft.template.sections) ...<Widget>[
                ScreenSection(
                  title: section.title,
                  child: Column(
                    children: <Widget>[
                      if (section.items.isEmpty)
                        Text(
                          'No items in this section.',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      for (final item in section.items)
                        _ItemTile(
                          item: item,
                          response: draft.responseFor(item.id),
                          onResult: (result) => _setResult(item, result),
                          onRemark: (remark) => _setRemark(item, remark),
                          onRemarkDone: _persist,
                          onPhoto: (fromGallery) =>
                              _addPhoto(item, fromGallery: fromGallery),
                        ),
                    ],
                  ),
                ),
              ],
              ScreenSection(
                title: 'Notes',
                child: TextField(
                  controller: _notes,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Anything else worth recording (optional)',
                  ),
                  onEditingComplete: _persist,
                ),
              ),
              ScreenSection(
                title: 'Signature',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (draft.signature != null) ...<Widget>[
                      Text(
                        'Signed by ${draft.signature!.signerName}'
                        '${draft.signature!.signerRole.isEmpty ? '' : ' (${draft.signature!.signerRole})'}'
                        ' at ${stampLabel(draft.signature!.signedAt)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        signatureCaveat,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.3,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    OutlinedButton.icon(
                      onPressed: _takeSignature,
                      icon: const Icon(Icons.draw_outlined),
                      label: Text(
                        draft.signature == null
                            ? 'Capture a signature (optional)'
                            : 'Replace the signature',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _file,
                icon: const Icon(Icons.lock_outline),
                label: const Text('File this inspection'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final yes = await confirm(
                    context,
                    title: 'Discard this run?',
                    message:
                        'The answers in this run are deleted. Nothing is '
                        'removed from the register, because this run was never '
                        'filed.',
                    confirmLabel: 'Discard it',
                  );
                  if (!yes || !context.mounted) return;
                  await _store.discardDraft();
                  if (!context.mounted) return;
                  Navigator.of(context).pop();
                },
                icon: const Icon(Icons.delete_outline),
                label: const Text('Discard this run'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One checklist item, with its four states on the face of it.
class _ItemTile extends StatelessWidget {
  const _ItemTile({
    required this.item,
    required this.response,
    required this.onResult,
    required this.onRemark,
    required this.onRemarkDone,
    required this.onPhoto,
  });

  final TemplateItem item;
  final ItemResponse response;
  final void Function(ItemResult? result) onResult;
  final void Function(String remark) onRemark;
  final Future<void> Function() onRemarkDone;
  final void Function(bool fromGallery) onPhoto;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final answered = response.isAnswered;
    final needsReason =
        response.isUnexplainedNotApplicable || response.isUnexplainedFail;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              item.ref.isEmpty ? item.text : '${item.ref}  ${item.text}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (item.guidance.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                item.guidance,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.3,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              answered ? response.resultLabel : 'NOT ANSWERED',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: answered
                    ? (response.isFail
                          ? AppTheme.severeInk
                          : response.isNotApplicable
                          ? AppTheme.warningInk
                          : AppTheme.goodInk)
                    : AppTheme.severeInk,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final result in ItemResult.values)
                  ChoiceChip(
                    label: Text(result.label),
                    selected: response.result == result,
                    onSelected: (selected) =>
                        onResult(selected ? result : null),
                  ),
                if (answered)
                  ActionChip(
                    avatar: const Icon(Icons.undo, size: 18),
                    label: const Text('Clear the answer'),
                    onPressed: () => onResult(null),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextFormField(
              initialValue: response.remark,
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: response.isNotApplicable
                    ? 'Why is this not applicable? (required)'
                    : response.isFail
                    ? 'What was wrong? (required)'
                    : 'Remark (optional)',
                errorText: needsReason
                    ? (response.isNotApplicable
                          ? 'A not-applicable with no reason hides a failing '
                                'item. Say why it does not apply.'
                          : 'Say what was wrong.')
                    : null,
                errorMaxLines: 3,
              ),
              onChanged: onRemark,
              onEditingComplete: onRemarkDone,
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => onPhoto(false),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Photo'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => onPhoto(true),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('From roll'),
                  ),
                ),
              ],
            ),
            if (response.photos.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                '${response.photos.length} photograph(s) attached, held on '
                'this device only',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
