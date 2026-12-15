import 'package:flutter_test/flutter_test.dart';
import 'package:inspection_checklist/data/register_repository.dart';
import 'package:inspection_checklist/data/register_store.dart';
import 'package:inspection_checklist/domain/dates.dart';
import 'package:inspection_checklist/domain/inspection.dart';
import 'package:inspection_checklist/domain/register.dart';
import 'package:inspection_checklist/domain/report_document.dart';
import 'package:inspection_checklist/domain/template.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

/// The save path is the only door into the register, so these tests are about
/// what it refuses as much as what it accepts.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RegisterStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    store = RegisterStore(
      RegisterRepository(await SharedPreferences.getInstance()),
    );
  });

  tearDown(() => store.dispose());

  InspectionDate today() => InspectionDate.from(DateTime.now());

  InspectionDraft draftFor(
    ChecklistTemplate template, {
    bool complete = false,
    String site = 'Substation B, feeder panel 3',
    String inspector = 'R. Nair',
    InspectionDate? date,
    String? supersedes,
    String supersedeReason = '',
    List<ItemResponse>? responses,
  }) {
    final draft = InspectionDraft(
      template: template,
      siteLabel: site,
      inspectionDate: date ?? today(),
      inspectorName: inspector,
      inspectorRole: 'commissioning technician',
      supersedesId: supersedes,
      supersedeReason: supersedeReason,
    );
    for (final response in responses ?? mixedResponses(answerLast: complete)) {
      draft.setResponse(response);
    }
    return draft;
  }

  Future<ChecklistTemplate> savedTemplate() => store.saveTemplate(
    title: 'Panel handover check',
    reference: 'SOP-7',
    sections: testTemplate().sections,
  );

  group('the recording time comes from the device, inside the save path', () {
    test('it is stamped close to now, and no caller supplied it', () async {
      final template = await savedTemplate();
      final before = DateTime.now();
      final outcome = await store.fileInspection(draftFor(template));
      final after = DateTime.now();

      expect(outcome.wasFiled, isTrue);
      final filed = outcome.filed!;
      expect(
        filed.recordedAt.isBefore(before.subtract(const Duration(seconds: 1))),
        isFalse,
      );
      expect(
        filed.recordedAt.isAfter(after.add(const Duration(seconds: 1))),
        isFalse,
      );
      // The asserted date and the recording time are separate fields.
      expect(filed.inspectionDate, today());
    });

    test('an inspection dated in the future is refused', () async {
      final template = await savedTemplate();
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final outcome = await store.fileInspection(
        draftFor(template, date: InspectionDate.from(tomorrow)),
      );

      expect(outcome.wasFiled, isFalse);
      expect(outcome.refusedBecause, contains('later than today'));
      expect(store.register.inspections, isEmpty);
    });
  });

  group('what the register refuses', () {
    test('a checklist with no items', () async {
      final empty = await store.saveTemplate(
        title: 'Nothing in it',
        reference: '',
        sections: const <TemplateSection>[],
      );
      final outcome = await store.fileInspection(draftFor(empty));
      expect(outcome.refusedBecause, contains('no items'));
    });

    test('an inspection that does not say what was inspected', () async {
      final template = await savedTemplate();
      final outcome = await store.fileInspection(
        draftFor(template, site: '   '),
      );
      expect(outcome.refusedBecause, contains('what was inspected'));
    });

    test('an inspection with nobody named as the inspector', () async {
      final template = await savedTemplate();
      final outcome = await store.fileInspection(
        draftFor(template, inspector: ''),
      );
      expect(outcome.refusedBecause, contains('who carried out'));
    });

    test('a not-applicable with no reason, naming the item', () async {
      final template = await savedTemplate();
      final outcome = await store.fileInspection(
        draftFor(
          template,
          responses: const <ItemResponse>[
            ItemResponse(itemId: 'it-1', result: ItemResult.pass),
            ItemResponse(itemId: 'it-2', result: ItemResult.pass),
            ItemResponse(itemId: 'it-3', result: ItemResult.notApplicable),
            ItemResponse(itemId: 'it-4', result: ItemResult.pass),
          ],
        ),
      );

      expect(outcome.wasFiled, isFalse);
      expect(outcome.refusedBecause, contains('needs a reason'));
      expect(outcome.refusedBecause, contains('2.1'));
      expect(store.register.inspections, isEmpty);
    });

    test('a failed item with no remark, naming the item', () async {
      final template = await savedTemplate();
      final outcome = await store.fileInspection(
        draftFor(
          template,
          responses: const <ItemResponse>[
            ItemResponse(itemId: 'it-4', result: ItemResult.fail),
          ],
        ),
      );
      expect(outcome.refusedBecause, contains('needs a remark'));
      expect(outcome.refusedBecause, contains('2.2'));
    });

    test('a correction that names an entry not in the register', () async {
      final template = await savedTemplate();
      final outcome = await store.fileInspection(
        draftFor(template, supersedes: 'i-nope', supersedeReason: 'typo'),
      );
      expect(outcome.refusedBecause, contains('not in this register'));
    });

    test('a correction with no reason', () async {
      final template = await savedTemplate();
      final first = await store.fileInspection(draftFor(template));
      final outcome = await store.fileInspection(
        draftFor(template, supersedes: first.filed!.id),
      );
      expect(outcome.refusedBecause, contains('what was wrong'));
    });

    test('a second correction of an entry already superseded', () async {
      final template = await savedTemplate();
      final first = await store.fileInspection(draftFor(template));
      final second = await store.fileInspection(
        draftFor(
          template,
          supersedes: first.filed!.id,
          supersedeReason: 'wrong panel number',
        ),
      );
      expect(second.wasFiled, isTrue);

      final third = await store.fileInspection(
        draftFor(
          template,
          supersedes: first.filed!.id,
          supersedeReason: 'again',
        ),
      );
      expect(third.refusedBecause, contains('already been superseded'));
    });
  });

  group('an incomplete run is filed as incomplete, never as complete', () {
    test('the unanswered item is stored as unanswered', () async {
      final template = await savedTemplate();
      final outcome = await store.fileInspection(draftFor(template));

      expect(outcome.wasFiled, isTrue);
      final filed = outcome.filed!;
      final unanswered = filed.responseFor('it-4');
      expect(unanswered, isNotNull);
      expect(unanswered!.isAnswered, isFalse);
      expect(unanswered.result, isNull);
      expect(unanswered.resultLabel, 'NOT ANSWERED');

      final summary = store.summaryOf(draftFor(template));
      expect(summary.stamp, 'INCOMPLETE');
      expect(summary.answered, 3);
    });

    test('every item of the snapshot is stored, answered or not', () async {
      final template = await savedTemplate();
      final draft = InspectionDraft(
        template: template,
        siteLabel: 'Panel 3',
        inspectionDate: today(),
        inspectorName: 'R. Nair',
      );
      draft.setResponse(
        const ItemResponse(itemId: 'it-1', result: ItemResult.pass),
      );
      final filed = (await store.fileInspection(draft)).filed!;

      expect(filed.responses.length, 4);
      expect(filed.responses.where((r) => r.isAnswered).length, 1);
    });
  });

  group('append-only', () {
    test('filing twice keeps both entries and chains them', () async {
      final template = await savedTemplate();
      final first = await store.fileInspection(draftFor(template));
      final second = await store.fileInspection(
        draftFor(
          template,
          supersedes: first.filed!.id,
          supersedeReason: 'earth reading transposed',
        ),
      );

      expect(store.register.inspections.length, 2);
      expect(store.register.isSuperseded(first.filed!.id), isTrue);
      expect(
        store.register.supersederOf(first.filed!.id)!.id,
        second.filed!.id,
      );
      expect(second.filed!.prevHash, first.filed!.entryHash);
      expect(store.verify().status, ChainStatus.intact);
    });

    test('the superseded entry is unchanged and still readable', () async {
      final template = await savedTemplate();
      final first = (await store.fileInspection(draftFor(template))).filed!;
      await store.fileInspection(
        draftFor(template, supersedes: first.id, supersedeReason: 'redone'),
      );

      final kept = store.register.inspectionById(first.id)!;
      expect(kept.entryHash, first.entryHash);
      expect(kept.responses.length, first.responses.length);
    });
  });

  group('a run in progress is not evidence', () {
    test('it is stored, but it is not in the chain', () async {
      final template = await savedTemplate();
      await store.startDraft(template);
      final draft = store.register.draft!;
      draft.siteLabel = 'Panel 3';
      draft.setResponse(
        const ItemResponse(itemId: 'it-1', result: ItemResult.pass),
      );
      await store.saveDraft(draft);

      expect(store.register.draft, isNotNull);
      expect(store.register.inspections, isEmpty);
      expect(store.verify().status, ChainStatus.empty);
    });

    test('filing clears it', () async {
      final template = await savedTemplate();
      await store.startDraft(template);
      final outcome = await store.fileInspection(draftFor(template));
      expect(outcome.wasFiled, isTrue);
      expect(store.register.draft, isNull);
    });

    test('it survives a reload of the stored document', () async {
      final template = await savedTemplate();
      await store.startDraft(template);
      final draft = store.register.draft!;
      draft.siteLabel = 'Panel 3';
      draft.setResponse(
        const ItemResponse(
          itemId: 'it-3',
          result: ItemResult.notApplicable,
          remark: 'no lamps fitted',
        ),
      );
      await store.saveDraft(draft);

      final reopened = RegisterStore(
        RegisterRepository(await SharedPreferences.getInstance()),
      );
      addTearDown(reopened.dispose);
      expect(reopened.register.draft, isNotNull);
      expect(reopened.register.draft!.siteLabel, 'Panel 3');
      expect(
        reopened.register.draft!.responseFor('it-3').remark,
        'no lamps fitted',
      );
      expect(reopened.register.inspections, isEmpty);
    });
  });

  group('editing a checklist leaves filed inspections alone', () {
    test('the filed entry keeps version 1, its wording and its hash', () async {
      final v1 = await savedTemplate();
      expect(v1.version, 1);
      final filed = (await store.fileInspection(draftFor(v1))).filed!;
      final hashBefore = filed.entryHash;

      // Reword an item, drop another, add a section: everything an operator
      // does to a checklist between jobs.
      final edited = await store.saveTemplate(
        id: v1.id,
        title: 'Panel handover check',
        reference: 'SOP-7 rev B',
        sections: <TemplateSection>[
          TemplateSection(
            id: 'sec-1',
            title: 'Before energising',
            items: <TemplateItem>[
              const TemplateItem(
                id: 'it-1',
                ref: '1.1',
                text: 'Earth continuity measured at every gland plate',
              ),
            ],
          ),
          const TemplateSection(
            id: 'sec-3',
            title: 'Paperwork',
            items: <TemplateItem>[
              TemplateItem(
                id: 'it-9',
                ref: '3.1',
                text: 'Test certificates filed',
              ),
            ],
          ),
        ],
      );

      expect(edited.version, 2);
      expect(store.register.templateById(v1.id)!.version, 2);

      // The filed inspection is untouched.
      final kept = store.register.inspectionById(filed.id)!;
      expect(kept.template.version, 1);
      expect(kept.template.itemCount, 4);
      expect(
        kept.template.itemById('it-1')!.text,
        'Earth continuity measured at the enclosure',
      );
      expect(kept.template.reference, 'SOP-7');
      expect(kept.template.sections.map((s) => s.id), <String>[
        'sec-1',
        'sec-2',
      ]);
      expect(kept.entryHash, hashBefore);
      expect(store.verify().status, ChainStatus.intact);

      // And its report prints the old wording, not the new.
      final html = reportHtml(
        kept,
        store.register,
        printedAt: DateTime(2026, 4, 1, 10),
      );
      expect(html, contains('Earth continuity measured at the enclosure'));
      expect(html, isNot(contains('every gland plate')));
      expect(html, contains('Panel handover check v1'));
      expect(html, isNot(contains('SOP-7 rev B')));
    });

    test('a run already open is against the copy it started with', () async {
      final v1 = await savedTemplate();
      await store.startDraft(v1);
      await store.saveTemplate(
        id: v1.id,
        title: 'Panel handover check',
        reference: 'SOP-7',
        sections: const <TemplateSection>[
          TemplateSection(
            id: 'sec-1',
            title: 'Before energising',
            items: <TemplateItem>[
              TemplateItem(id: 'it-1', ref: '1.1', text: 'Changed mid-walk'),
            ],
          ),
        ],
      );

      expect(store.register.draft!.template.version, 1);
      expect(store.register.draft!.template.itemCount, 4);
    });

    test('saving with nothing changed does not cost a version', () async {
      final v1 = await savedTemplate();
      final again = await store.saveTemplate(
        id: v1.id,
        title: 'Panel handover check',
        reference: 'SOP-7',
        sections: testTemplate().sections,
      );
      expect(again.version, 1);
    });

    test('retiring a checklist leaves filed inspections printable', () async {
      final template = await savedTemplate();
      final filed = (await store.fileInspection(draftFor(template))).filed!;
      await store.removeTemplate(template.id);

      expect(store.register.templates, isEmpty);
      expect(store.register.inspectionById(filed.id), isNotNull);
      final html = reportHtml(
        store.register.inspectionById(filed.id)!,
        store.register,
        printedAt: DateTime(2026, 4, 1, 10),
      );
      expect(html, contains('Earth continuity measured at the enclosure'));
    });

    test('filedCountForTemplate counts runs at any version', () async {
      final template = await savedTemplate();
      await store.fileInspection(draftFor(template));
      expect(store.register.filedCountForTemplate(template.id), 1);
    });
  });

  group('storage', () {
    test('a device with no storage still runs, and says so', () async {
      final offline = RegisterStore(RegisterRepository.unavailable());
      addTearDown(offline.dispose);
      final template = await offline.saveTemplate(
        title: 'Panel handover check',
        reference: '',
        sections: testTemplate().sections,
      );
      final outcome = await offline.fileInspection(draftFor(template));

      expect(outcome.wasFiled, isTrue);
      expect(outcome.isSafe, isFalse);
      expect(outcome.storageProblem, contains('only in memory'));
      expect(offline.isPersistent, isFalse);
    });

    test('a register that will not parse blocks filing', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        RegisterRepository.storageKey: '{not json',
      });
      final broken = RegisterStore(
        RegisterRepository(await SharedPreferences.getInstance()),
      );
      addTearDown(broken.dispose);

      expect(broken.loadProblem, isNotNull);
      final outcome = await broken.fileInspection(draftFor(testTemplate()));
      expect(outcome.wasFiled, isFalse);
      expect(outcome.refusedBecause, contains('would not parse'));
    });

    test('a filed register round-trips through storage unchanged', () async {
      final template = await savedTemplate();
      await store.fileInspection(
        draftFor(
          template,
          complete: true,
          responses: mixedResponses(
            answerLast: true,
            failPhotos: <InspectionPhoto>[testPhoto()],
          ),
        ),
      );

      final reopened = RegisterStore(
        RegisterRepository(await SharedPreferences.getInstance()),
      );
      addTearDown(reopened.dispose);
      expect(reopened.register.inspections.length, 1);
      expect(reopened.verify().status, ChainStatus.intact);
      expect(reopened.register.headHash, store.register.headHash);
    });

    test('delete all data empties the register', () async {
      final template = await savedTemplate();
      await store.fileInspection(draftFor(template));
      await store.deleteEverything();

      expect(store.register.inspections, isEmpty);
      expect(store.register.templates, isEmpty);
      expect(store.register.headHash, chainGenesis);
    });
  });
}
