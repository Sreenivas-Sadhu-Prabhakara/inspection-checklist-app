import 'package:inspection_checklist/domain/dates.dart';
import 'package:inspection_checklist/domain/inspection.dart';
import 'package:inspection_checklist/domain/register.dart';
import 'package:inspection_checklist/domain/template.dart';

/// A checklist with two sections and four items, enough to have every state on
/// one report. The content is deliberately generic: this app ships no
/// checklist content and its tests do not pretend to either.
ChecklistTemplate testTemplate({
  String id = 't-1',
  int version = 1,
  String title = 'Panel handover check',
  String reference = 'SOP-7',
}) => ChecklistTemplate(
  id: id,
  title: title,
  version: version,
  reference: reference,
  revisedAt: DateTime(2026, 3, 1, 9),
  sections: const <TemplateSection>[
    TemplateSection(
      id: 'sec-1',
      title: 'Before energising',
      items: <TemplateItem>[
        TemplateItem(
          id: 'it-1',
          ref: '1.1',
          text: 'Earth continuity measured at the enclosure',
          guidance: 'Record the reading in the remark.',
        ),
        TemplateItem(
          id: 'it-2',
          ref: '1.2',
          text: 'Covers and barriers fitted',
        ),
      ],
    ),
    TemplateSection(
      id: 'sec-2',
      title: 'After energising',
      items: <TemplateItem>[
        TemplateItem(id: 'it-3', ref: '2.1', text: 'Indication lamps working'),
        TemplateItem(id: 'it-4', ref: '2.2', text: 'Door interlock operates'),
      ],
    ),
  ],
);

/// Answers for the four items of [testTemplate]: one pass, one fail with a
/// remark, one not-applicable with a reason, and one left untouched.
List<ItemResponse> mixedResponses({
  bool answerLast = false,
  String naReason = 'no lamps fitted on this panel type',
  String failRemark = 'interlock sticks when the door is closed slowly',
  List<InspectionPhoto> failPhotos = const <InspectionPhoto>[],
}) => <ItemResponse>[
  const ItemResponse(
    itemId: 'it-1',
    result: ItemResult.pass,
    remark: '0.2 ohm',
  ),
  const ItemResponse(itemId: 'it-2', result: ItemResult.pass),
  ItemResponse(
    itemId: 'it-3',
    result: ItemResult.notApplicable,
    remark: naReason,
  ),
  if (answerLast)
    ItemResponse(
      itemId: 'it-4',
      result: ItemResult.fail,
      remark: failRemark,
      photos: failPhotos,
    )
  else
    const ItemResponse(itemId: 'it-4'),
];

/// An entry built straight, with its hash computed properly, for tests that
/// need a register that verifies.
///
/// Tests about the save path use [RegisterStore] instead: this helper exists
/// for the chain, the printed report and the finding checks, which take a
/// register as a given.
Inspection sealedInspection({
  required String prevHash,
  String id = 'i-1',
  ChecklistTemplate? template,
  String siteLabel = 'Substation B, feeder panel 3',
  InspectionDate inspectionDate = const InspectionDate(2026, 3, 10),
  DateTime? recordedAt,
  String inspectorName = 'R. Nair',
  String inspectorRole = 'commissioning technician',
  List<ItemResponse>? responses,
  CapturedSignature? signature,
  String notes = '',
  String? supersedesId,
  String supersedeReason = '',
}) {
  final snapshot = template ?? testTemplate();
  Inspection build(String entryHash) => Inspection(
    id: id,
    template: snapshot,
    siteLabel: siteLabel,
    inspectionDate: inspectionDate,
    recordedAt: recordedAt ?? DateTime(2026, 3, 10, 16, 20),
    inspectorName: inspectorName,
    inspectorRole: inspectorRole,
    responses: responses ?? mixedResponses(),
    prevHash: prevHash,
    entryHash: entryHash,
    signature: signature,
    notes: notes,
    supersedesId: supersedesId,
    supersedeReason: supersedeReason,
  );
  return build(hashForInspection(build(''), prevHash));
}

/// A register with [count] entries chained properly, one per day.
Register chainedRegister(int count) {
  var register = Register.empty.copyWith(
    organisationName: 'Meridian Inspection Services',
    templates: <ChecklistTemplate>[testTemplate()],
  );
  for (var i = 0; i < count; i++) {
    register = register.appended(
      sealedInspection(
        id: 'i-${i + 1}',
        inspectionDate: InspectionDate(2026, 3, 10 + i),
        recordedAt: DateTime(2026, 3, 10 + i, 16, 20),
        prevHash: register.headHash,
      ),
    );
  }
  return register;
}

/// A signature with two short strokes, so a test has something to hash and
/// something to draw.
CapturedSignature testSignature({
  String signerName = 'A. Dela Cruz',
  String signerRole = 'client representative',
}) => CapturedSignature(
  signerName: signerName,
  signerRole: signerRole,
  signedAt: DateTime(2026, 3, 10, 16, 25),
  strokes: const <List<SignaturePoint>>[
    <SignaturePoint>[
      SignaturePoint(10, 80),
      SignaturePoint(40, 30),
      SignaturePoint(70, 90),
    ],
    <SignaturePoint>[SignaturePoint(90, 40), SignaturePoint(140, 60)],
  ],
  padWidth: 600,
  padHeight: 200,
);

/// A one-pixel JPEG, so a test can put a real image in a report without
/// carrying a photograph around.
const String tinyJpegBase64 =
    '/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRof'
    'Hh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/wAALCAABAAEBAREA/8QAFAAB'
    'AAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AKp//2Q==';

InspectionPhoto testPhoto({String id = 'p-1', String caption = ''}) =>
    InspectionPhoto(
      id: id,
      takenAt: DateTime(2026, 3, 10, 15, 55),
      bytesBase64: tinyJpegBase64,
      caption: caption,
    );
