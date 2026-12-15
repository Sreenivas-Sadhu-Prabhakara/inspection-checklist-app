/// Counting an inspection honestly.
///
/// This file exists because of one failure mode: a checklist with holes in it
/// printing a report that reads like a clean inspection. Everything here keeps
/// four states apart - **answered pass**, **answered fail**, **answered not
/// applicable**, and **not answered at all** - and every headline it produces
/// states how many of the template's items were actually answered.
///
/// There is no code path in this file, or anywhere else in the app, that turns
/// an unanswered item into a pass, or a not-applicable into a pass.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dates.dart';
import 'inspection.dart';
import 'template.dart';

/// How loud a finding is.
enum FindingLevel { severe, warning, notice }

/// Something a reader of the report has to be told.
class Finding {
  const Finding(this.level, this.text);

  final FindingLevel level;
  final String text;

  String get levelLabel => switch (level) {
    FindingLevel.severe => 'SERIOUS',
    FindingLevel.warning => 'WARNING',
    FindingLevel.notice => 'NOTE',
  };
}

/// What an inspection covered, as counts that cannot be rounded into a verdict.
enum CoverageVerdict {
  /// The template has no items. Nothing was inspected and nothing can be.
  noItems,

  /// At least one item was never answered.
  incomplete,

  /// Every item answered, and at least one failed.
  failuresRecorded,

  /// Every item answered, none failed. Still not printed as a bare "PASS":
  /// the not-applicable count goes with it, always.
  answeredNoFailures,
}

/// The counts behind every headline this app prints.
class InspectionSummary {
  const InspectionSummary({
    required this.items,
    required this.answered,
    required this.passed,
    required this.failed,
    required this.notApplicable,
    required this.unansweredItemIds,
    required this.unexplainedNotApplicable,
    required this.unexplainedFails,
    required this.orphanResponses,
    required this.photos,
  });

  /// Counts the responses against the template they were answered on.
  ///
  /// [responses] may be short, long, out of order or hold ids the template
  /// does not contain. An item with no response is counted as **not
  /// answered**, and a response for an unknown item is counted as an
  /// [orphanResponses] rather than quietly dropped.
  factory InspectionSummary.of(
    ChecklistTemplate template,
    List<ItemResponse> responses,
  ) {
    final byId = <String, ItemResponse>{
      for (final response in responses) response.itemId: response,
    };
    final itemIds = template.allItems.map((i) => i.id).toSet();

    var answered = 0;
    var passed = 0;
    var failed = 0;
    var notApplicable = 0;
    var unexplainedNa = 0;
    var unexplainedFail = 0;
    var photos = 0;
    final unansweredItemIds = <String>[];

    for (final item in template.allItems) {
      final response = byId[item.id];
      photos += response?.photos.length ?? 0;
      if (response == null || !response.isAnswered) {
        unansweredItemIds.add(item.id);
        continue;
      }
      answered++;
      switch (response.result!) {
        case ItemResult.pass:
          passed++;
        case ItemResult.fail:
          failed++;
          if (response.isUnexplainedFail) unexplainedFail++;
        case ItemResult.notApplicable:
          notApplicable++;
          if (response.isUnexplainedNotApplicable) unexplainedNa++;
      }
    }

    final orphans = <String>[
      for (final response in responses)
        if (!itemIds.contains(response.itemId)) response.itemId,
    ];

    return InspectionSummary(
      items: template.itemCount,
      answered: answered,
      passed: passed,
      failed: failed,
      notApplicable: notApplicable,
      unansweredItemIds: List<String>.unmodifiable(unansweredItemIds),
      unexplainedNotApplicable: unexplainedNa,
      unexplainedFails: unexplainedFail,
      orphanResponses: List<String>.unmodifiable(orphans),
      photos: photos,
    );
  }

  /// Items in the template snapshot this inspection was run on.
  final int items;

  /// Items somebody actually answered. Never inferred from anything.
  final int answered;

  final int passed;
  final int failed;
  final int notApplicable;

  /// The items nobody answered, by id, so the report can name them.
  final List<String> unansweredItemIds;

  /// Not-applicable answers with no reason given. The save path refuses to
  /// file one; a non-zero count here means a stored register holds one.
  final int unexplainedNotApplicable;

  /// Failures with nothing written about them.
  final int unexplainedFails;

  /// Answers whose item is not in the template snapshot. Should be impossible;
  /// reported loudly rather than hidden if it ever happens.
  final List<String> orphanResponses;

  final int photos;

  int get unanswered => unansweredItemIds.length;

  bool get isComplete => items > 0 && unanswered == 0;

  CoverageVerdict get verdict {
    if (items == 0) return CoverageVerdict.noItems;
    if (unanswered > 0) return CoverageVerdict.incomplete;
    if (failed > 0) return CoverageVerdict.failuresRecorded;
    return CoverageVerdict.answeredNoFailures;
  }

  /// The short stamp that goes at the top of the report and on every list row.
  /// An incomplete inspection says INCOMPLETE before it says anything else.
  String get stamp => switch (verdict) {
    CoverageVerdict.noItems => 'NOTHING INSPECTED',
    CoverageVerdict.incomplete => 'INCOMPLETE',
    CoverageVerdict.failuresRecorded => 'FAILURES RECORDED',
    CoverageVerdict.answeredNoFailures => 'COMPLETE, NO FAILURES',
  };

  /// `7 of 12 items answered: 5 pass, 1 fail, 1 not applicable`.
  ///
  /// Every count, every time. There is deliberately no form of this sentence
  /// that omits the answered count, and no verdict word that travels without
  /// it.
  String get countsLine =>
      '$answered of $items items answered: $passed pass, $failed fail, '
      '$notApplicable not applicable'
      '${unanswered > 0 ? ', $unanswered NOT ANSWERED' : ''}';

  String get headline => '$stamp - $countsLine';
}

/// Everything a reader of this inspection has to be told, loudest first.
///
/// The same list appears in the app and on the printed report. A caveat the
/// client cannot see is a caveat that gets argued about later.
List<Finding> findingsFor(Inspection inspection) {
  final summary = InspectionSummary.of(
    inspection.template,
    inspection.responses,
  );
  final findings = <Finding>[];

  if (summary.items == 0) {
    findings.add(
      const Finding(
        FindingLevel.severe,
        'The template this inspection was run on has no items in it, so '
        'nothing was inspected. This report is not evidence that anything was '
        'checked.',
      ),
    );
  }

  if (summary.unanswered > 0) {
    findings.add(
      Finding(
        FindingLevel.severe,
        'This inspection is INCOMPLETE: ${summary.unanswered} of '
        '${summary.items} items were never answered. An unanswered item is '
        'not a pass and not a not-applicable - nobody has said anything about '
        'it. They are listed by name below.',
      ),
    );
  }

  if (summary.failed > 0) {
    findings.add(
      Finding(
        FindingLevel.warning,
        '${summary.failed} item(s) failed. A failed item is a finding against '
        'the thing inspected, not against this report.',
      ),
    );
  }

  if (summary.unexplainedNotApplicable > 0) {
    findings.add(
      Finding(
        FindingLevel.severe,
        '${summary.unexplainedNotApplicable} item(s) are marked not '
        'applicable with no reason given. The app refuses to file those, so '
        'this entry was not written by this version of the app, or the stored '
        'register has been altered.',
      ),
    );
  }

  if (summary.unexplainedFails > 0) {
    findings.add(
      Finding(
        FindingLevel.severe,
        '${summary.unexplainedFails} failed item(s) have no remark. The app '
        'refuses to file those, so this entry was not written by this version '
        'of the app, or the stored register has been altered.',
      ),
    );
  }

  if (summary.orphanResponses.isNotEmpty) {
    findings.add(
      Finding(
        FindingLevel.severe,
        '${summary.orphanResponses.length} answer(s) in this entry refer to '
        'items that are not in the template snapshot it carries. Something is '
        'wrong with the stored record; do not rely on the counts above.',
      ),
    );
  }

  if (summary.notApplicable > 0) {
    findings.add(
      Finding(
        FindingLevel.notice,
        '${summary.notApplicable} item(s) were marked not applicable, with a '
        'reason each. They were not inspected and are not passes.',
      ),
    );
  }

  if (!inspection.contemporaneous) {
    findings.add(
      Finding(
        FindingLevel.warning,
        'Recorded ${inspection.daysLate} day(s) after the inspection date it '
        'asserts (inspected ${inspection.inspectionDate.label}, recorded '
        '${stampLabel(inspection.recordedAt)} by the device clock).',
      ),
    );
  }

  final signature = inspection.signature;
  if (signature == null) {
    findings.add(
      const Finding(
        FindingLevel.notice,
        'Nobody signed this inspection on the device. Nothing is missing from '
        'the record; there is simply no signature to show.',
      ),
    );
  } else if (!signature.hasMarks) {
    findings.add(
      const Finding(
        FindingLevel.warning,
        'A signer is named but the signature pad is empty.',
      ),
    );
  }

  if (summary.failed > 0) {
    final failsWithoutPhoto = inspection.responses
        .where((r) => r.isFail && r.photos.isEmpty)
        .length;
    if (failsWithoutPhoto > 0) {
      findings.add(
        Finding(
          FindingLevel.notice,
          '$failsWithoutPhoto failed item(s) have no photograph attached.',
        ),
      );
    }
  }

  if (inspection.isCorrection) {
    findings.add(
      Finding(
        FindingLevel.warning,
        'This entry is a correction that supersedes an earlier filed '
        'inspection. Reason given: '
        '${inspection.supersedeReason.isEmpty ? 'none' : inspection.supersedeReason}.',
      ),
    );
  }

  return findings;
}
