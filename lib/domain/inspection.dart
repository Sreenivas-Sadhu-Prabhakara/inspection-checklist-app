/// One inspection run, and the answers in it.
///
/// ## Three states, not two
///
/// Every item on a checklist is in one of **four** states, and the difference
/// between the first and the rest is the whole point of this app:
///
/// * **not answered** - nobody has said anything about this item yet. It is not
///   a pass, it is not a fail, and it is not "not applicable". It is a hole in
///   the inspection.
/// * **pass**, **fail**, **not applicable** - somebody looked and said so.
///
/// A checklist with unanswered items must never produce a report that reads
/// like a clean inspection, so "answered" is modelled separately from the
/// answer itself: [ItemResponse.result] is nullable, and every count the
/// report prints says how many items were actually answered.
///
/// A **not applicable** answer carries a reason, always, enforced in the save
/// path. An unexplained NA is how a failing item disappears from a report.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dates.dart';
import 'template.dart';

/// The canonical form filed entries are hashed under. See `register.dart`.
const String inspectionCanonicalVersionV1 = 'inspection-entry-v1';

/// What an inspector said about one item.
enum ItemResult {
  pass('pass', 'PASS'),
  fail('fail', 'FAIL'),
  notApplicable('na', 'NOT APPLICABLE');

  const ItemResult(this.code, this.label);

  /// The stored form. Never change these strings: they are hashed.
  final String code;

  /// What is printed.
  final String label;

  static ItemResult? byCode(Object? code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

/// A photograph attached to one item, held on this device only.
class InspectionPhoto {
  const InspectionPhoto({
    required this.id,
    required this.takenAt,
    required this.bytesBase64,
    this.mimeType = 'image/jpeg',
    this.caption = '',
  });

  final String id;

  /// Device clock when the picture was taken into the app.
  final DateTime takenAt;

  /// The image itself. Never leaves the device; embedded as a `data:` URI in
  /// the printable report so the report needs no network either.
  final String bytesBase64;

  final String mimeType;
  final String caption;

  String get dataUri => 'data:$mimeType;base64,$bytesBase64';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'takenAt': takenAt.toUtc().toIso8601String(),
    'mimeType': mimeType,
    'caption': caption,
    'bytesBase64': bytesBase64,
  };

  static InspectionPhoto? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final bytes = raw['bytesBase64'];
    final takenAt = DateTime.tryParse(
      raw['takenAt'] is String ? raw['takenAt'] as String : '',
    );
    if (id is! String || id.isEmpty) return null;
    if (bytes is! String || bytes.isEmpty) return null;
    if (takenAt == null) return null;
    return InspectionPhoto(
      id: id,
      takenAt: takenAt,
      bytesBase64: bytes,
      mimeType: raw['mimeType'] is String
          ? raw['mimeType'] as String
          : 'image/jpeg',
      caption: raw['caption'] is String ? raw['caption'] as String : '',
    );
  }
}

/// One answer, or the absence of one.
class ItemResponse {
  const ItemResponse({
    required this.itemId,
    this.result,
    this.remark = '',
    this.photos = const <InspectionPhoto>[],
  });

  final String itemId;

  /// **Null means not answered.** Not a pass.
  final ItemResult? result;

  /// Why it failed, why it is not applicable, or anything worth saying about a
  /// pass. Required by the save path for a fail and for a not-applicable.
  final String remark;

  final List<InspectionPhoto> photos;

  bool get isAnswered => result != null;
  bool get isFail => result == ItemResult.fail;
  bool get isNotApplicable => result == ItemResult.notApplicable;

  /// A not-applicable with nothing said about why. The save path refuses one;
  /// this getter exists so a register read back from storage can still be
  /// reported honestly rather than silently accepted.
  bool get isUnexplainedNotApplicable =>
      isNotApplicable && remark.trim().isEmpty;

  bool get isUnexplainedFail => isFail && remark.trim().isEmpty;

  /// What goes in the result column of the report.
  String get resultLabel => result?.label ?? 'NOT ANSWERED';

  ItemResponse copyWith({
    ItemResult? result,
    bool clearResult = false,
    String? remark,
    List<InspectionPhoto>? photos,
  }) => ItemResponse(
    itemId: itemId,
    result: clearResult ? null : (result ?? this.result),
    remark: remark ?? this.remark,
    photos: photos ?? this.photos,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'itemId': itemId,
    'result': result?.code,
    'remark': remark,
    'photos': photos.map((p) => p.toJson()).toList(),
  };

  static ItemResponse? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final itemId = raw['itemId'];
    if (itemId is! String || itemId.isEmpty) return null;
    final photos = <InspectionPhoto>[];
    final rawPhotos = raw['photos'];
    if (rawPhotos is List) {
      for (final photo in rawPhotos) {
        final parsed = InspectionPhoto.fromJson(photo);
        if (parsed != null) photos.add(parsed);
      }
    }
    return ItemResponse(
      itemId: itemId,
      // An unreadable result code reads back as not answered, never as a pass.
      result: ItemResult.byCode(raw['result']),
      remark: raw['remark'] is String ? raw['remark'] as String : '',
      photos: photos,
    );
  }
}

/// One point of a signature stroke, in the pad's own pixels.
///
/// Integers, because the strokes are hashed into the chain and a binary float
/// that round-trips differently on another platform would break a chain that
/// nobody had touched.
class SignaturePoint {
  const SignaturePoint(this.x, this.y);

  final int x;
  final int y;

  List<int> toJson() => <int>[x, y];

  static SignaturePoint? fromJson(Object? raw) {
    if (raw is! List || raw.length != 2) return null;
    final x = raw[0];
    final y = raw[1];
    if (x is! int || y is! int) return null;
    return SignaturePoint(x, y);
  }
}

/// What a signature on a tablet actually evidences.
///
/// One string, used in the app, in the printable report and quoted in the
/// README, so the three can never drift apart. Tested.
const String signatureCaveat =
    'This signature evidences that someone drew it on this device at the time '
    'shown. It does not verify who they are: the name and role below were '
    'typed in, and nothing in this app checks them against an identity '
    'document, a licence register or an employer. It is not a digital '
    'signature, it is not certified, and nothing here makes it legally '
    'binding.';

/// A signature captured on the device, with who the signer said they were.
class CapturedSignature {
  const CapturedSignature({
    required this.signerName,
    required this.signerRole,
    required this.signedAt,
    required this.strokes,
    required this.padWidth,
    required this.padHeight,
  });

  /// Typed in by whoever signed. Never verified by this app.
  final String signerName;

  /// Typed in: "client representative", "QA engineer", "site in-charge".
  final String signerRole;

  /// Device clock at the moment the signature was accepted.
  final DateTime signedAt;

  /// The strokes, in capture order. Each is a polyline.
  final List<List<SignaturePoint>> strokes;

  /// The size of the pad the strokes were drawn on, so the report can scale
  /// them without distorting the shape.
  final int padWidth;
  final int padHeight;

  bool get hasMarks => strokes.any((s) => s.isNotEmpty);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'signerName': signerName,
    'signerRole': signerRole,
    'signedAt': signedAt.toUtc().toIso8601String(),
    'padWidth': padWidth,
    'padHeight': padHeight,
    'strokes': strokes.map((s) => s.map((p) => p.toJson()).toList()).toList(),
  };

  static CapturedSignature? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final signedAt = DateTime.tryParse(
      raw['signedAt'] is String ? raw['signedAt'] as String : '',
    );
    if (signedAt == null) return null;
    final strokes = <List<SignaturePoint>>[];
    final rawStrokes = raw['strokes'];
    if (rawStrokes is List) {
      for (final stroke in rawStrokes) {
        if (stroke is! List) continue;
        final points = <SignaturePoint>[];
        for (final point in stroke) {
          final parsed = SignaturePoint.fromJson(point);
          if (parsed != null) points.add(parsed);
        }
        if (points.isNotEmpty) strokes.add(points);
      }
    }
    final width = raw['padWidth'];
    final height = raw['padHeight'];
    return CapturedSignature(
      signerName: raw['signerName'] is String
          ? raw['signerName'] as String
          : '',
      signerRole: raw['signerRole'] is String
          ? raw['signerRole'] as String
          : '',
      signedAt: signedAt,
      strokes: strokes,
      padWidth: width is int && width > 0 ? width : 600,
      padHeight: height is int && height > 0 ? height : 200,
    );
  }
}

/// An inspection being run. **Not evidence**: it is not in the chain, it has
/// no recording time, and it can be changed freely until it is filed.
///
/// It is kept in the same local document as the register so a technician who
/// loses the app mid-walk does not lose the morning's answers, and every
/// screen that shows it says, in those words, that it has not been filed.
class InspectionDraft {
  InspectionDraft({
    required this.template,
    this.siteLabel = '',
    this.inspectionDate,
    this.inspectorName = '',
    this.inspectorRole = '',
    this.notes = '',
    this.supersedesId,
    this.supersedeReason = '',
    Map<String, ItemResponse>? responses,
    this.signature,
  }) : responses = responses ?? <String, ItemResponse>{};

  /// The snapshot this run is against. Taken when the run starts and never
  /// refreshed from the live template, so editing the template mid-walk
  /// cannot change the questions already answered.
  final ChecklistTemplate template;

  /// What was inspected: a site, a panel, a machine, a flat number. The
  /// operator's own words.
  String siteLabel;

  /// Asserted by the inspector. The recording time is not here, and there is
  /// nowhere in this class to put one.
  InspectionDate? inspectionDate;

  String inspectorName;
  String inspectorRole;
  String notes;

  /// Set when this run is a correction of an entry already filed.
  String? supersedesId;
  String supersedeReason;

  /// By item id. An item with no entry here has not been answered.
  final Map<String, ItemResponse> responses;

  CapturedSignature? signature;

  ItemResponse responseFor(String itemId) =>
      responses[itemId] ?? ItemResponse(itemId: itemId);

  void setResponse(ItemResponse response) {
    responses[response.itemId] = response;
  }

  /// Answers, in template order, including the unanswered ones. The order
  /// matters: it is the order the report prints and the order the hash covers.
  List<ItemResponse> get orderedResponses => <ItemResponse>[
    for (final item in template.allItems) responseFor(item.id),
  ];

  Map<String, dynamic> toJson() => <String, dynamic>{
    'template': template.toJson(),
    'siteLabel': siteLabel,
    'inspectionDate': inspectionDate?.iso,
    'inspectorName': inspectorName,
    'inspectorRole': inspectorRole,
    'notes': notes,
    'supersedesId': supersedesId,
    'supersedeReason': supersedeReason,
    'responses': orderedResponses.map((r) => r.toJson()).toList(),
    'signature': signature?.toJson(),
  };

  static InspectionDraft? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final template = ChecklistTemplate.fromJson(raw['template']);
    if (template == null) return null;
    final responses = <String, ItemResponse>{};
    final rawResponses = raw['responses'];
    if (rawResponses is List) {
      for (final response in rawResponses) {
        final parsed = ItemResponse.fromJson(response);
        if (parsed != null) responses[parsed.itemId] = parsed;
      }
    }
    String str(Object? v) => v is String ? v : '';
    return InspectionDraft(
      template: template,
      siteLabel: str(raw['siteLabel']),
      inspectionDate: InspectionDate.parse(
        raw['inspectionDate'] is String
            ? raw['inspectionDate'] as String
            : null,
      ),
      inspectorName: str(raw['inspectorName']),
      inspectorRole: str(raw['inspectorRole']),
      notes: str(raw['notes']),
      supersedesId: raw['supersedesId'] is String
          ? raw['supersedesId'] as String
          : null,
      supersedeReason: str(raw['supersedeReason']),
      responses: responses,
      signature: CapturedSignature.fromJson(raw['signature']),
    );
  }
}

/// A filed inspection. Append-only: once this object is in the register it is
/// never edited and never deleted, and there is no code path in this app that
/// does either.
class Inspection {
  const Inspection({
    required this.id,
    required this.template,
    required this.siteLabel,
    required this.inspectionDate,
    required this.recordedAt,
    required this.inspectorName,
    required this.inspectorRole,
    required this.responses,
    required this.prevHash,
    required this.entryHash,
    this.canonicalVersion = inspectionCanonicalVersionV1,
    this.signature,
    this.notes = '',
    this.supersedesId,
    this.supersedeReason = '',
  });

  final String id;

  /// The template **as it was** when this inspection was run. A complete copy,
  /// not a reference: this is what makes an old report still true.
  final ChecklistTemplate template;

  final String siteLabel;

  /// Asserted by the inspector.
  final InspectionDate inspectionDate;

  /// Device clock, read in the save path at the moment of filing. Separate
  /// from [inspectionDate] on purpose, and shown separately everywhere.
  final DateTime recordedAt;

  final String inspectorName;
  final String inspectorRole;

  /// In template order, one per item, answered or not.
  final List<ItemResponse> responses;

  final String prevHash;
  final String entryHash;

  /// Which canonical form [entryHash] was computed under.
  final String canonicalVersion;

  final CapturedSignature? signature;
  final String notes;

  /// The entry this one corrects. The corrected entry stays in the register.
  final String? supersedesId;
  final String supersedeReason;

  bool get isCorrection => (supersedesId ?? '').isNotEmpty;

  /// Filed on the day it says it inspected.
  bool get contemporaneous =>
      InspectionDate.from(recordedAt.toLocal()) == inspectionDate;

  /// Days between the inspection date and the day it was filed; 0 when filed
  /// on the day.
  int get daysLate =>
      inspectionDate.daysUntil(InspectionDate.from(recordedAt.toLocal()));

  String get filingLabel => contemporaneous
      ? 'Filed on the day of inspection'
      : 'FILED $daysLate DAY(S) AFTER THE INSPECTION DATE';

  ItemResponse? responseFor(String itemId) {
    for (final response in responses) {
      if (response.itemId == itemId) return response;
    }
    return null;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'canonicalVersion': canonicalVersion,
    'template': template.toJson(),
    'siteLabel': siteLabel,
    'inspectionDate': inspectionDate.iso,
    'recordedAt': recordedAt.toUtc().toIso8601String(),
    'inspectorName': inspectorName,
    'inspectorRole': inspectorRole,
    'responses': responses.map((r) => r.toJson()).toList(),
    'signature': signature?.toJson(),
    'notes': notes,
    'supersedesId': supersedesId,
    'supersedeReason': supersedeReason,
    'prevHash': prevHash,
    'entryHash': entryHash,
  };

  /// Reads one entry back. Anything that cannot be placed in time, or that has
  /// no template snapshot, is dropped - and dropping it makes the chain verify
  /// as broken at that point, which is the correct outcome.
  static Inspection? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final template = ChecklistTemplate.fromJson(raw['template']);
    final date = InspectionDate.parse(
      raw['inspectionDate'] is String ? raw['inspectionDate'] as String : null,
    );
    final recordedAt = DateTime.tryParse(
      raw['recordedAt'] is String ? raw['recordedAt'] as String : '',
    );
    if (id is! String || id.isEmpty) return null;
    if (template == null || date == null || recordedAt == null) return null;
    final responses = <ItemResponse>[];
    final rawResponses = raw['responses'];
    if (rawResponses is List) {
      for (final response in rawResponses) {
        final parsed = ItemResponse.fromJson(response);
        if (parsed != null) responses.add(parsed);
      }
    }
    String str(Object? v) => v is String ? v : '';
    return Inspection(
      id: id,
      template: template,
      siteLabel: str(raw['siteLabel']),
      inspectionDate: date,
      recordedAt: recordedAt,
      inspectorName: str(raw['inspectorName']),
      inspectorRole: str(raw['inspectorRole']),
      responses: responses,
      prevHash: str(raw['prevHash']),
      entryHash: str(raw['entryHash']),
      canonicalVersion: raw['canonicalVersion'] is String
          ? raw['canonicalVersion'] as String
          : inspectionCanonicalVersionV1,
      signature: CapturedSignature.fromJson(raw['signature']),
      notes: str(raw['notes']),
      supersedesId: raw['supersedesId'] is String
          ? raw['supersedesId'] as String
          : null,
      supersedeReason: str(raw['supersedeReason']),
    );
  }
}
