import 'package:flutter/foundation.dart';

import '../domain/dates.dart';
import '../domain/inspection.dart';
import '../domain/register.dart';
import '../domain/summary.dart';
import '../domain/template.dart';
import 'register_repository.dart';

/// What happened when a run was offered to the register.
class FileOutcome {
  const FileOutcome._({this.filed, this.refusedBecause, this.storageProblem});

  /// The register would not take this run. [refusedBecause] says why, in words
  /// meant for the person holding the tablet.
  const FileOutcome.refused(String reason) : this._(refusedBecause: reason);

  /// It is in the register. [storageProblem] is non-null when the device would
  /// not keep it, which the screens must show: an inspection that only exists
  /// in memory is not evidence.
  const FileOutcome.filed(Inspection entry, {String? storageProblem})
    : this._(filed: entry, storageProblem: storageProblem);

  final Inspection? filed;
  final String? refusedBecause;
  final String? storageProblem;

  bool get wasFiled => filed != null;
  bool get isSafe => wasFiled && storageProblem == null;
}

/// Holds the one register this device has, and is the **only** way anything
/// gets into it.
///
/// Three rules live here and nowhere else, which is what makes them rules:
///
/// * the recording time of an inspection comes from the device clock, read
///   inside [fileInspection]. [InspectionDraft] has no field for it, so no
///   screen, no import and no test can supply one;
/// * an inspection is appended, hashed into the chain, and never changed
///   again. There is no update and no delete for a filed inspection, anywhere
///   in the app;
/// * a not-applicable answer and a failed item must each carry a reason. An
///   unexplained NA is how a failing item disappears from a report, so the
///   register will not take one.
class RegisterStore extends ChangeNotifier {
  RegisterStore(this._repository) : _register = _repository.load();

  final RegisterRepository _repository;

  Register _register;
  Register get register => _register;

  /// Whether the device gave the app anywhere to keep the register.
  bool get isPersistent => _repository.isPersistent;

  /// Set when the stored register would not parse. Filing is blocked while it
  /// is set, so a damaged register is never written over.
  String? get loadProblem => _repository.loadProblem;

  String? _saveProblem;

  /// Set when the last write did not reach the device.
  String? get saveProblem => _saveProblem;

  int _sequence = 0;

  /// Ids only have to be unique inside one device's register, so the clock
  /// plus a counter is enough and keeps the app free of another dependency.
  /// They carry no site, client or person.
  String newId(String prefix) {
    _sequence++;
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    return '$prefix-$stamp-$_sequence';
  }

  /// The chain, re-walked now.
  ChainVerification verify() => verifyRegisterChain(_register);

  Future<void> _commit(Register next) async {
    _register = next;
    notifyListeners();
    final ok = await _repository.save(next);
    final problem = ok
        ? null
        : 'This device would not store the last change. Anything filed since '
              'the app opened exists only in memory and will be lost.';
    if (problem != _saveProblem) {
      _saveProblem = problem;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------ the gate

  /// Files one run, or refuses it and says why.
  ///
  /// The recording time is read from the device clock **here**, once, and
  /// nothing the caller passes can influence it.
  ///
  /// An **incomplete** run is accepted: a real inspection gets interrupted,
  /// and refusing to record what was done would lose the work. What is never
  /// accepted is an incomplete run that looks complete - the entry keeps every
  /// unanswered item as unanswered, and the report stamps it INCOMPLETE and
  /// names them.
  Future<FileOutcome> fileInspection(InspectionDraft draft) async {
    final blocked = _repository.loadProblem;
    if (blocked != null) return FileOutcome.refused(blocked);

    final template = draft.template;
    if (template.itemCount == 0) {
      return const FileOutcome.refused(
        'This checklist has no items, so there is nothing to inspect. Add '
        'items to the template first.',
      );
    }

    if (draft.siteLabel.trim().isEmpty) {
      return const FileOutcome.refused(
        'Say what was inspected - the site, the unit, the machine. A report '
        'that does not name what it is about is not evidence of anything.',
      );
    }

    if (draft.inspectorName.trim().isEmpty) {
      return const FileOutcome.refused(
        'Say who carried out the inspection. The name is typed in and this '
        'app does not verify it, but an unattributed inspection report is not '
        'worth filing.',
      );
    }

    final date = draft.inspectionDate;
    if (date == null) {
      return const FileOutcome.refused(
        'Give the date the inspection was carried out.',
      );
    }

    // The device clock, inside the save path. The one and only source.
    final recordedAt = DateTime.now();
    final today = InspectionDate.from(recordedAt);

    if (date.isAfter(today)) {
      return FileOutcome.refused(
        'An inspection cannot be filed for ${date.label}: that is later than '
        'today (${today.label}) on this device.',
      );
    }

    final responses = draft.orderedResponses;

    final unexplainedNa = <String>[
      for (final response in responses)
        if (response.isUnexplainedNotApplicable)
          template.itemById(response.itemId)?.label ?? response.itemId,
    ];
    if (unexplainedNa.isNotEmpty) {
      return FileOutcome.refused(
        'Every "not applicable" needs a reason, because an unexplained NA is '
        'how a failing item disappears from a report. Missing on: '
        '${unexplainedNa.join('; ')}.',
      );
    }

    final unexplainedFail = <String>[
      for (final response in responses)
        if (response.isUnexplainedFail)
          template.itemById(response.itemId)?.label ?? response.itemId,
    ];
    if (unexplainedFail.isNotEmpty) {
      return FileOutcome.refused(
        'Every failed item needs a remark saying what was wrong. Missing on: '
        '${unexplainedFail.join('; ')}.',
      );
    }

    final supersedesId = draft.supersedesId;
    if (supersedesId != null && supersedesId.isNotEmpty) {
      final target = _register.inspectionById(supersedesId);
      if (target == null) {
        return const FileOutcome.refused(
          'This correction names an inspection that is not in this register.',
        );
      }
      if (_register.isSuperseded(supersedesId)) {
        return const FileOutcome.refused(
          'That inspection has already been superseded by a later one. '
          'Supersede the entry that currently stands.',
        );
      }
      if (draft.supersedeReason.trim().isEmpty) {
        return const FileOutcome.refused(
          'A correction has to say what was wrong with the entry it '
          'supersedes. Both entries stay in the register, and a reader needs '
          'to know why there are two.',
        );
      }
    }

    final prevHash = _register.headHash;
    final id = newId('i');

    // One field list, built twice: once to hash, once sealed with that hash.
    Inspection build(String entryHash) => Inspection(
      id: id,
      template: template,
      siteLabel: draft.siteLabel.trim(),
      inspectionDate: date,
      recordedAt: recordedAt,
      inspectorName: draft.inspectorName.trim(),
      inspectorRole: draft.inspectorRole.trim(),
      responses: List<ItemResponse>.unmodifiable(responses),
      prevHash: prevHash,
      entryHash: entryHash,
      signature: draft.signature,
      notes: draft.notes.trim(),
      supersedesId: (supersedesId ?? '').isEmpty ? null : supersedesId,
      supersedeReason: draft.supersedeReason.trim(),
    );

    final sealed = build(hashForInspection(build(''), prevHash));
    await _commit(_register.appended(sealed).withDraft(null));
    return FileOutcome.filed(sealed, storageProblem: _saveProblem);
  }

  /// The counts for a run in progress, so a screen can show "7 of 12
  /// answered" from the same code the report uses.
  InspectionSummary summaryOf(InspectionDraft draft) =>
      InspectionSummary.of(draft.template, draft.orderedResponses);

  // --------------------------------------------------------- the templates

  /// Saves a template, bumping its version when anything in it changed.
  ///
  /// Inspections already filed against an earlier version are not touched:
  /// each carries its own complete snapshot, so a report printed years later
  /// still shows the checklist that was actually walked.
  Future<ChecklistTemplate> saveTemplate({
    String? id,
    required String title,
    required String reference,
    required List<TemplateSection> sections,
  }) async {
    final existing = id == null ? null : _register.templateById(id);
    final candidate = ChecklistTemplate(
      id: id ?? newId('t'),
      title: title.trim(),
      version: existing?.version ?? 1,
      reference: reference.trim(),
      revisedAt: existing?.revisedAt,
      sections: sections,
    );
    // Only a real change costs a version. Saving a screen twice should not
    // leave two versions of the same checklist in the record.
    final changed =
        existing == null ||
        templateDigest(existing) != templateDigest(candidate);
    final next = changed
        ? candidate.copyWith(
            version: existing == null ? 1 : existing.version + 1,
            revisedAt: DateTime.now(),
          )
        : existing;
    await _commit(_register.withTemplate(next));
    return next;
  }

  /// Takes a template out of the list offered for new runs. Filed inspections
  /// keep theirs.
  Future<void> removeTemplate(String id) =>
      _commit(_register.withoutTemplate(id));

  // ------------------------------------------------------------- the draft

  /// Starts a run against a **copy** of the template as it stands now. Editing
  /// the template after this point cannot change the questions in this run.
  Future<InspectionDraft> startDraft(
    ChecklistTemplate template, {
    String? supersedesId,
  }) async {
    final draft = InspectionDraft(
      template: template,
      inspectionDate: InspectionDate.from(DateTime.now()),
      supersedesId: supersedesId,
    );
    await _commit(_register.withDraft(draft));
    return draft;
  }

  /// Persists the run in progress. It is kept in the same document as the
  /// register so a tablet that sleeps mid-walk does not lose the morning's
  /// answers - but it is **not** in the chain and it is not evidence, and
  /// every screen that shows it says so.
  Future<void> saveDraft(InspectionDraft draft) =>
      _commit(_register.withDraft(draft));

  Future<void> discardDraft() => _commit(_register.withDraft(null));

  Future<void> setOrganisationName(String name) =>
      _commit(_register.copyWith(organisationName: name.trim()));

  /// Empties the register on this device. There is no copy anywhere else, so
  /// the caller confirms first.
  Future<void> deleteEverything() async {
    await _repository.clear();
    _register = Register.empty;
    _saveProblem = null;
    notifyListeners();
  }
}
