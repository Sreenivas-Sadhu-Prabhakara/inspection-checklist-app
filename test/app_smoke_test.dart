import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inspection_checklist/data/photo_capture.dart';
import 'package:inspection_checklist/data/register_repository.dart';
import 'package:inspection_checklist/data/register_store.dart';
import 'package:inspection_checklist/domain/dates.dart';
import 'package:inspection_checklist/domain/inspection.dart';
import 'package:inspection_checklist/domain/template.dart';
import 'package:inspection_checklist/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

/// Drives the real widget tree.
///
/// These cover what a unit test cannot: that an untouched item reads as NOT
/// ANSWERED on the screen as well as in the data, that the app refuses to file
/// an unexplained not-applicable out loud, that a camera failure is shown
/// rather than swallowed, and that the signature screen says what the
/// signature is worth before anybody signs.
class FakeCapture extends PhotoCapture {
  FakeCapture({this.problem});

  final String? problem;
  int calls = 0;

  @override
  Future<CaptureResult> capture({bool fromGallery = false}) async {
    calls++;
    if (problem != null) return CaptureResult(problem: problem);
    return CaptureResult(photo: testPhoto(id: 'p-$calls'));
  }
}

Future<RegisterStore> pumpApp(
  WidgetTester tester, {
  PhotoCapture? capture,
}) async {
  // Tall, so a long form does not need scrolling in every test.
  tester.view.physicalSize = const Size(1000, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = RegisterStore(
    RegisterRepository(await SharedPreferences.getInstance()),
  );
  await tester.pumpWidget(
    InspectionChecklistApp(store: store, capture: capture),
  );
  await tester.pumpAndSettle();
  return store;
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).first);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ChecklistTemplate> seedTemplate(RegisterStore store) =>
      store.saveTemplate(
        title: 'Panel handover check',
        reference: 'SOP-7',
        sections: testTemplate().sections,
      );

  Future<void> openRun(WidgetTester tester) async {
    await tapText(tester, 'Start an inspection');
    await tapText(tester, 'Panel handover check v1');
  }

  testWidgets('an untouched item reads NOT ANSWERED and files as incomplete', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await seedTemplate(store);
    await tester.pumpAndSettle();
    await openRun(tester);

    expect(find.text('NOT FILED YET'), findsOneWidget);
    expect(find.textContaining('0 of 4 items answered'), findsWidgets);
    expect(find.text('NOT ANSWERED'), findsNWidgets(4));

    await tester.enterText(find.byType(TextField).at(0), 'Feeder panel 3');
    await tester.enterText(find.byType(TextField).at(1), 'R. Nair');
    await tester.pumpAndSettle();

    // Answer three of the four items: pass, pass, not applicable.
    await tester.tap(find.widgetWithText(ChoiceChip, 'PASS').at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'PASS').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'NOT APPLICABLE').at(2));
    await tester.pumpAndSettle();

    expect(find.textContaining('3 of 4 items answered'), findsWidgets);
    expect(find.text('NOT ANSWERED'), findsOneWidget);
    // The not-applicable says it needs a reason, on the item itself.
    expect(
      find.textContaining('A not-applicable with no reason hides'),
      findsOneWidget,
    );

    // Filing warns that it is incomplete before anything else.
    await tapText(tester, 'File this inspection');
    expect(find.text('File it INCOMPLETE?'), findsOneWidget);
    expect(
      find.textContaining('will be filed as NOT ANSWERED - not as passes'),
      findsOneWidget,
    );
    await tapText(tester, 'File it incomplete');

    // And is then refused, because the not-applicable has no reason.
    expect(find.text('Not filed'), findsOneWidget);
    expect(find.textContaining('needs a reason'), findsOneWidget);
    expect(store.register.inspections, isEmpty);
    await tapText(tester, 'OK');

    // Give the reason and file for real.
    await tester.enterText(
      find.byType(TextField).at(5),
      'no lamps fitted on this panel type',
    );
    await tester.pumpAndSettle();
    await tapText(tester, 'File this inspection');
    await tapText(tester, 'File it incomplete');

    expect(store.register.inspections.length, 1);
    final filed = store.register.inspections.single;
    expect(filed.responseFor('it-4')!.isAnswered, isFalse);
    expect(filed.template.version, 1);

    // The screen that opens is the filed entry, stamped INCOMPLETE.
    expect(find.text('INCOMPLETE'), findsWidgets);
    expect(
      find.textContaining(
        '3 of 4 items answered: 2 pass, 0 fail, 1 not applicable, '
        '1 NOT ANSWERED',
      ),
      findsWidgets,
    );
    expect(find.text('2.2  Door interlock operates'), findsWidgets);
  });

  testWidgets('a camera failure is shown, never swallowed', (tester) async {
    final capture = FakeCapture(
      problem:
          'No photograph was taken: the camera could not be used on this '
          'device (PlatformException).',
    );
    final store = await pumpApp(tester, capture: capture);
    await seedTemplate(store);
    await tester.pumpAndSettle();
    await openRun(tester);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Photo').first);
    await tester.pumpAndSettle();

    expect(capture.calls, 1);
    expect(find.text('No photograph was attached'), findsOneWidget);
    expect(find.textContaining('camera could not be used'), findsOneWidget);
  });

  testWidgets('a photograph attaches to the item it is evidence for', (
    tester,
  ) async {
    final capture = FakeCapture();
    final store = await pumpApp(tester, capture: capture);
    await seedTemplate(store);
    await tester.pumpAndSettle();
    await openRun(tester);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Photo').first);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('1 photograph(s) attached, held on this device only'),
      findsOneWidget,
    );
    expect(store.register.draft!.responseFor('it-1').photos.length, 1);
  });

  testWidgets('the signature screen says what a signature is worth', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await seedTemplate(store);
    await tester.pumpAndSettle();
    await openRun(tester);

    await tapText(tester, 'Capture a signature (optional)');
    expect(find.text('What this signature is, and is not'), findsOneWidget);
    expect(find.textContaining('does not verify who they are'), findsOneWidget);
    expect(
      find.textContaining('nothing here makes it legally binding'),
      findsOneWidget,
    );

    // No name: refused.
    await tapText(tester, 'Attach this signature');
    expect(find.text('Who signed?'), findsOneWidget);
    await tapText(tester, 'OK');

    await tester.enterText(find.byType(TextField).at(0), 'A. Dela Cruz');
    await tester.pumpAndSettle();

    // A name but an empty pad: still refused, out loud.
    await tapText(tester, 'Attach this signature');
    expect(find.text('The pad is empty'), findsOneWidget);
    await tapText(tester, 'OK');

    await tester.dragFrom(
      tester.getCenter(find.byKey(const ValueKey<String>('signature-pad'))),
      const Offset(40, 20),
    );
    await tester.pumpAndSettle();
    await tapText(tester, 'Attach this signature');

    expect(store.register.draft!.signature, isNotNull);
    expect(store.register.draft!.signature!.signerName, 'A. Dela Cruz');
    expect(find.textContaining('Signed by A. Dela Cruz'), findsOneWidget);
  });

  testWidgets('a checklist is written in the app, not shipped with it', (
    tester,
  ) async {
    final store = await pumpApp(tester);

    expect(find.text('Write your first checklist'), findsOneWidget);
    await tapText(tester, 'Write your first checklist');
    expect(
      find.textContaining('This app ships no checklist content'),
      findsOneWidget,
    );

    await tapText(tester, 'New checklist');
    await tester.enterText(find.byType(TextField).at(0), 'Genset monthly');
    await tester.pumpAndSettle();

    // The dialog's own fields, not the screen's behind it.
    final dialogFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );

    await tapText(tester, 'Add section');
    await tester.enterText(dialogFields.first, 'Before start');
    await tester.pumpAndSettle();
    await tapText(tester, 'OK');

    await tapText(tester, 'Add item');
    await tester.enterText(dialogFields.first, 'Coolant level');
    await tester.pumpAndSettle();
    await tapText(tester, 'OK');
    expect(find.text('Coolant level'), findsOneWidget);

    await tapText(tester, 'Save checklist');
    expect(find.text('Checklist saved'), findsOneWidget);
    expect(find.textContaining('version 1'), findsOneWidget);
    await tapText(tester, 'OK');

    final saved = store.register.templates.single;
    expect(saved.title, 'Genset monthly');
    expect(saved.version, 1);
    expect(saved.itemCount, 1);
    expect(saved.allItems.single.text, 'Coolant level');
  });

  testWidgets('a filed inspection has no edit and no delete', (tester) async {
    final store = await pumpApp(tester);
    final template = await seedTemplate(store);
    final draft = InspectionDraft(
      template: template,
      siteLabel: 'Feeder panel 3',
      inspectionDate: InspectionDate.from(DateTime.now()),
      inspectorName: 'R. Nair',
    );
    for (final response in mixedResponses(answerLast: true)) {
      draft.setResponse(response);
    }
    expect((await store.fileInspection(draft)).wasFiled, isTrue);
    await tester.pumpAndSettle();

    await tapText(tester, 'Feeder panel 3');
    expect(find.text('FAILURES RECORDED'), findsWidgets);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    expect(
      find.textContaining('There is no edit and no delete'),
      findsOneWidget,
    );
    expect(find.text('File a correction that supersedes this'), findsOneWidget);
  });
}
