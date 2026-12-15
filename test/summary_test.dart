import 'package:flutter_test/flutter_test.dart';
import 'package:inspection_checklist/domain/dates.dart';
import 'package:inspection_checklist/domain/inspection.dart';
import 'package:inspection_checklist/domain/register.dart';
import 'package:inspection_checklist/domain/summary.dart';
import 'package:inspection_checklist/domain/template.dart';

import 'support.dart';

/// The counting rules. Every one of these is about the same failure: a
/// checklist with holes in it reading as a clean inspection.
void main() {
  final template = testTemplate();

  group('answered is counted apart from pass, fail and not applicable', () {
    test('an item with no response at all is not answered, and not a pass', () {
      final summary = InspectionSummary.of(template, const <ItemResponse>[]);

      expect(summary.items, 4);
      expect(summary.answered, 0);
      expect(summary.unanswered, 4);
      expect(summary.passed, 0);
      expect(summary.failed, 0);
      expect(summary.notApplicable, 0);
      expect(summary.isComplete, isFalse);
      expect(summary.verdict, CoverageVerdict.incomplete);
      expect(summary.stamp, 'INCOMPLETE');
      expect(summary.countsLine, contains('0 of 4 items answered'));
      expect(summary.countsLine, contains('4 NOT ANSWERED'));
    });

    test('a response with a null result is not answered either', () {
      final summary = InspectionSummary.of(template, <ItemResponse>[
        const ItemResponse(itemId: 'it-1', remark: 'started typing a note'),
      ]);

      expect(summary.answered, 0);
      expect(summary.unanswered, 4);
      expect(summary.unansweredItemIds, contains('it-1'));
    });

    test('the mixed case counts every state separately', () {
      final summary = InspectionSummary.of(template, mixedResponses());

      expect(summary.answered, 3);
      expect(summary.passed, 2);
      expect(summary.notApplicable, 1);
      expect(summary.failed, 0);
      expect(summary.unanswered, 1);
      expect(summary.unansweredItemIds, <String>['it-4']);
      expect(
        summary.countsLine,
        '3 of 4 items answered: 2 pass, 0 fail, 1 not applicable, '
        '1 NOT ANSWERED',
      );
    });

    test('every item answered, none failed, says so with the NA count', () {
      final summary = InspectionSummary.of(
        template,
        mixedResponses(answerLast: true),
      );

      expect(summary.answered, 4);
      expect(summary.failed, 1);
      expect(summary.isComplete, isTrue);
      expect(summary.verdict, CoverageVerdict.failuresRecorded);
      expect(summary.stamp, 'FAILURES RECORDED');

      final clean = InspectionSummary.of(template, const <ItemResponse>[
        ItemResponse(itemId: 'it-1', result: ItemResult.pass),
        ItemResponse(itemId: 'it-2', result: ItemResult.pass),
        ItemResponse(
          itemId: 'it-3',
          result: ItemResult.notApplicable,
          remark: 'no lamps fitted',
        ),
        ItemResponse(itemId: 'it-4', result: ItemResult.pass),
      ]);
      expect(clean.verdict, CoverageVerdict.answeredNoFailures);
      expect(clean.stamp, 'COMPLETE, NO FAILURES');
      // Even the best case carries the breakdown: 3 passes and 1 NA is not
      // "all passed".
      expect(
        clean.countsLine,
        '4 of 4 items answered: 3 pass, 0 fail, 1 not applicable',
      );
      expect(clean.headline, startsWith('COMPLETE, NO FAILURES - '));
    });

    test('a template with no items is never a pass', () {
      const emptyTemplate = ChecklistTemplate(
        id: 't-0',
        title: 'Empty',
        version: 1,
      );
      final summary = InspectionSummary.of(
        emptyTemplate,
        const <ItemResponse>[],
      );

      expect(summary.items, 0);
      expect(summary.isComplete, isFalse);
      expect(summary.verdict, CoverageVerdict.noItems);
      expect(summary.stamp, 'NOTHING INSPECTED');
    });
  });

  group('a not-applicable carries a reason', () {
    test('one without a reason is counted and reported', () {
      final summary = InspectionSummary.of(template, const <ItemResponse>[
        ItemResponse(itemId: 'it-1', result: ItemResult.pass),
        ItemResponse(itemId: 'it-2', result: ItemResult.pass),
        ItemResponse(itemId: 'it-3', result: ItemResult.notApplicable),
        ItemResponse(itemId: 'it-4', result: ItemResult.pass),
      ]);

      expect(summary.notApplicable, 1);
      expect(summary.unexplainedNotApplicable, 1);
    });

    test('whitespace is not a reason', () {
      const response = ItemResponse(
        itemId: 'it-3',
        result: ItemResult.notApplicable,
        remark: '   ',
      );
      expect(response.isUnexplainedNotApplicable, isTrue);
    });

    test('a fail with no remark is counted too', () {
      final summary = InspectionSummary.of(template, const <ItemResponse>[
        ItemResponse(itemId: 'it-4', result: ItemResult.fail),
      ]);
      expect(summary.failed, 1);
      expect(summary.unexplainedFails, 1);
    });
  });

  test(
    'an answer for an item outside the snapshot is an orphan, not a pass',
    () {
      final summary = InspectionSummary.of(template, const <ItemResponse>[
        ItemResponse(itemId: 'it-1', result: ItemResult.pass),
        ItemResponse(itemId: 'it-99', result: ItemResult.pass),
      ]);

      expect(summary.answered, 1);
      expect(summary.orphanResponses, <String>['it-99']);
    },
  );

  test('photographs are counted only on items the snapshot holds', () {
    final summary = InspectionSummary.of(template, <ItemResponse>[
      ItemResponse(
        itemId: 'it-1',
        result: ItemResult.pass,
        photos: <InspectionPhoto>[
          testPhoto(),
          testPhoto(id: 'p-2'),
        ],
      ),
    ]);
    expect(summary.photos, 2);
  });

  group('findings say what is wrong, loudly', () {
    test('an incomplete inspection is a severe finding', () {
      final findings = findingsFor(sealedInspection(prevHash: chainGenesis));
      expect(
        findings.any(
          (f) =>
              f.level == FindingLevel.severe &&
              f.text.contains('INCOMPLETE') &&
              f.text.contains('1 of 4 items'),
        ),
        isTrue,
      );
    });

    test('an unexplained NA in a stored entry is reported as serious', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        responses: const <ItemResponse>[
          ItemResponse(itemId: 'it-1', result: ItemResult.pass),
          ItemResponse(itemId: 'it-2', result: ItemResult.pass),
          ItemResponse(itemId: 'it-3', result: ItemResult.notApplicable),
          ItemResponse(itemId: 'it-4', result: ItemResult.pass),
        ],
      );
      final findings = findingsFor(entry);
      expect(
        findings.any(
          (f) =>
              f.level == FindingLevel.severe &&
              f.text.contains('not applicable with no reason given'),
        ),
        isTrue,
      );
    });

    test('a late filing is a finding with the number of days', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        inspectionDate: const InspectionDate(2026, 3, 10),
        recordedAt: DateTime(2026, 3, 14, 9),
      );
      expect(entry.contemporaneous, isFalse);
      expect(entry.daysLate, 4);
      expect(
        findingsFor(entry).any((f) => f.text.contains('4 day(s) after')),
        isTrue,
      );
    });

    test('no signature is a note, not a failure', () {
      final findings = findingsFor(sealedInspection(prevHash: chainGenesis));
      expect(
        findings.any(
          (f) =>
              f.level == FindingLevel.notice &&
              f.text.contains('Nobody signed'),
        ),
        isTrue,
      );
    });
  });
}
