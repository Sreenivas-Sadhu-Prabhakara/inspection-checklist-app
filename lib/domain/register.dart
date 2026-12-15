/// The register of filed inspections, and the hash chain over it.
///
/// ## What the chain is
///
/// Every filed inspection stores the sha256 of the entry before it
/// (`prevHash`) and the sha256 of its own canonical form, which includes that
/// `prevHash` (`entryHash`). The canonical form covers the template snapshot,
/// every answer, every remark, a digest of every photograph and of the
/// signature strokes. Change one character of one stored entry and its own
/// hash no longer matches the recomputed one, and the link every later entry
/// depends on breaks too. [verifyRegisterChain] re-walks the whole chain and
/// **names the entry where it breaks**.
///
/// ## What the chain is not
///
/// It shows that the register has not been *altered or reordered* since it was
/// written. It does not show:
///
/// * **Tail truncation.** Deleting the last k entries leaves a chain that
///   verifies perfectly, because nothing inside the register records how long
///   it ought to be. The defence lives outside the register: every printed
///   report carries the head hash and the entry count at the moment it was
///   printed, so a client holding last month's report can see that this
///   month's register is shorter or has a different head.
/// * **Authorship.** There is no key and no signature over the chain. Anyone
///   with the app and the device could build a fresh register with a
///   consistent chain. What they cannot do is quietly change one line of a
///   register that somebody already holds a hash of.
/// * **Identity.** The signature captured on an inspection is a drawing plus a
///   typed name. See `signatureCaveat` in `inspection.dart`.
/// * **Truth.** An intact chain over an inspection that lies is an intact
///   chain over a lie. The chain protects the record, not the facts.
///
/// ## Canonical form and its version tag
///
/// The string that gets hashed is tagged [inspectionCanonicalVersionV1]. Each
/// entry stores the version it was hashed under and is always re-hashed under
/// that version, so adding a field in a future `-v2` form leaves every chain
/// filed under `-v1` verifying exactly as before. An entry stored under a
/// version this build does not know is reported as **unverifiable**, never as
/// intact.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'dates.dart';
import 'inspection.dart';
import 'template.dart';

/// What the first entry's `prevHash` is. A fixed, tagged string rather than an
/// empty one, so an entry can never be re-pointed at the genesis by having its
/// `prevHash` blanked.
const String chainGenesis = 'inspection-chain-genesis-v1';

/// The whole local record: the templates, the inspections in filing order, and
/// the one unfiled run in progress. Immutable; every change returns a new
/// [Register].
class Register {
  const Register({
    this.organisationName = '',
    this.templates = const <ChecklistTemplate>[],
    this.inspections = const <Inspection>[],
    this.draft,
  });

  static const Register empty = Register();

  /// Printed on the report as the firm that carried out the inspection.
  final String organisationName;

  /// The templates offered for a new run. Editable; see `template.dart`.
  final List<ChecklistTemplate> templates;

  /// **Filing order**, oldest first. This is the chain's order and it is never
  /// re-sorted: a chain that is re-sorted is a chain that is broken.
  final List<Inspection> inspections;

  /// The run in progress, if any. Not in the chain, not evidence, and every
  /// screen that shows it says so.
  final InspectionDraft? draft;

  // ------------------------------------------------------------- queries

  ChecklistTemplate? templateById(String id) {
    for (final template in templates) {
      if (template.id == id) return template;
    }
    return null;
  }

  Inspection? inspectionById(String id) {
    for (final inspection in inspections) {
      if (inspection.id == id) return inspection;
    }
    return null;
  }

  /// 1-based position in the register, or 0 when not present. Printed on the
  /// report as "entry 7 of 12".
  int serialOf(String id) {
    for (var i = 0; i < inspections.length; i++) {
      if (inspections[i].id == id) return i + 1;
    }
    return 0;
  }

  /// The ids a later correction says it replaces.
  Set<String> get supersededIds {
    final out = <String>{};
    for (final inspection in inspections) {
      final target = inspection.supersedesId;
      if (target != null && target.isNotEmpty) out.add(target);
    }
    return out;
  }

  bool isSuperseded(String id) => supersededIds.contains(id);

  /// The entry that corrected [id], if one did.
  Inspection? supersederOf(String id) {
    for (final inspection in inspections) {
      if (inspection.supersedesId == id) return inspection;
    }
    return null;
  }

  /// Newest inspection date first, for the list on the home screen.
  List<Inspection> get newestFirst {
    final out = List<Inspection>.of(inspections);
    out.sort((a, b) {
      final byDate = b.inspectionDate.compareTo(a.inspectionDate);
      if (byDate != 0) return byDate;
      return b.recordedAt.compareTo(a.recordedAt);
    });
    return out;
  }

  /// How many filed inspections were run on a template, at any version. Shown
  /// before an edit, because the edit does not touch any of them.
  int filedCountForTemplate(String templateId) =>
      inspections.where((i) => i.template.id == templateId).length;

  /// The hash of the last entry, or [chainGenesis] when nothing is filed. This
  /// is the value worth sending to the client: it changes whenever anything in
  /// the register changes, including an entry being added.
  String get headHash =>
      inspections.isEmpty ? chainGenesis : inspections.last.entryHash;

  // ------------------------------------------------------------ mutation

  /// Appends one filed inspection. The only shape of change the inspection
  /// list has: there is no update and no delete, by design.
  Register appended(Inspection inspection) =>
      copyWith(inspections: <Inspection>[...inspections, inspection]);

  Register withTemplate(ChecklistTemplate template) {
    final next = List<ChecklistTemplate>.of(templates);
    final at = next.indexWhere((t) => t.id == template.id);
    if (at >= 0) {
      next[at] = template;
    } else {
      next.add(template);
    }
    return copyWith(templates: next);
  }

  /// Takes a template out of the list offered for new runs. Inspections
  /// already filed against it are untouched and still render from their own
  /// snapshot, which is the whole point of carrying one.
  Register withoutTemplate(String id) =>
      copyWith(templates: templates.where((t) => t.id != id).toList());

  Register withDraft(InspectionDraft? draft) => Register(
    organisationName: organisationName,
    templates: templates,
    inspections: inspections,
    draft: draft,
  );

  Register copyWith({
    String? organisationName,
    List<ChecklistTemplate>? templates,
    List<Inspection>? inspections,
  }) => Register(
    organisationName: organisationName ?? this.organisationName,
    templates: templates ?? this.templates,
    inspections: inspections ?? this.inspections,
    draft: draft,
  );

  // ------------------------------------------------------------- storage

  Map<String, dynamic> toJson() => <String, dynamic>{
    'version': 1,
    'organisationName': organisationName,
    'templates': templates.map((t) => t.toJson()).toList(),
    'inspections': inspections.map((i) => i.toJson()).toList(),
    'draft': draft?.toJson(),
  };

  static Register fromJson(Object? raw) {
    if (raw is! Map) return Register.empty;
    final templates = <ChecklistTemplate>[];
    final rawTemplates = raw['templates'];
    if (rawTemplates is List) {
      for (final template in rawTemplates) {
        final parsed = ChecklistTemplate.fromJson(template);
        if (parsed != null && templates.every((t) => t.id != parsed.id)) {
          templates.add(parsed);
        }
      }
    }
    final inspections = <Inspection>[];
    final rawInspections = raw['inspections'];
    if (rawInspections is List) {
      for (final inspection in rawInspections) {
        final parsed = Inspection.fromJson(inspection);
        if (parsed != null && inspections.every((i) => i.id != parsed.id)) {
          inspections.add(parsed);
        }
      }
    }
    return Register(
      organisationName: raw['organisationName'] is String
          ? raw['organisationName'] as String
          : '',
      templates: templates,
      inspections: inspections,
      draft: InspectionDraft.fromJson(raw['draft']),
    );
  }
}

// ---------------------------------------------------------------- the chain

/// One field of the canonical form.
///
/// Length-prefixed and escaped, so no two different entries can produce the
/// same canonical string by having a value that contains a separator.
String _f(String key, Object? value) {
  final text = value == null ? '' : '$value';
  final escaped = text.replaceAll(r'\', r'\\').replaceAll('\n', r'\n');
  return '$key:${escaped.length}:$escaped\n';
}

String sha256Hex(String input) => sha256.convert(utf8.encode(input)).toString();

/// The digest of a template snapshot, so the chain covers every word of the
/// checklist the inspection was run on without carrying it all into one
/// string twice.
String templateDigest(ChecklistTemplate template) {
  final b = StringBuffer();
  b.write(_f('templateForm', 'inspection-template-v1'));
  b.write(_f('templateId', template.id));
  b.write(_f('templateTitle', template.title));
  b.write(_f('templateVersion', template.version));
  b.write(_f('templateReference', template.reference));
  b.write(_f('sectionCount', template.sections.length));
  for (final section in template.sections) {
    b.write(_f('sectionId', section.id));
    b.write(_f('sectionTitle', section.title));
    b.write(_f('sectionItems', section.items.length));
    for (final item in section.items) {
      b.write(_f('itemId', item.id));
      b.write(_f('itemRef', item.ref));
      b.write(_f('itemText', item.text));
      b.write(_f('itemGuidance', item.guidance));
    }
  }
  return sha256Hex(b.toString());
}

/// The exact bytes that get hashed for an entry under `inspection-entry-v1`.
///
/// **Do not change this function.** A future field goes into a new
/// `_canonicalV2` with its own version tag; entries filed under v1 keep
/// hashing through this one, so old chains keep verifying. That is the whole
/// reason the version tag exists.
String _canonicalV1(Inspection entry, String prevHash) {
  final b = StringBuffer();
  b.write(_f('form', inspectionCanonicalVersionV1));
  b.write(_f('prev', prevHash));
  b.write(_f('id', entry.id));

  // The snapshot, through its digest: the chain covers the questions as well
  // as the answers, so an item's wording cannot be changed under a filed
  // inspection.
  b.write(_f('templateId', entry.template.id));
  b.write(_f('templateVersion', entry.template.version));
  b.write(_f('templateDigest', templateDigest(entry.template)));

  b.write(_f('site', entry.siteLabel));
  b.write(_f('inspectionDate', entry.inspectionDate.iso));
  b.write(_f('recordedAt', entry.recordedAt.toUtc().toIso8601String()));
  b.write(_f('inspectorName', entry.inspectorName));
  b.write(_f('inspectorRole', entry.inspectorRole));
  b.write(_f('supersedes', entry.supersedesId ?? ''));
  b.write(_f('supersedeReason', entry.supersedeReason));

  b.write(_f('responseCount', entry.responses.length));
  for (final response in entry.responses) {
    b.write(_f('itemId', response.itemId));
    // "unanswered" is a value in the hash, not an absence: an unanswered item
    // cannot be turned into a pass, or a pass into an unanswered item, without
    // breaking the chain.
    b.write(_f('result', response.result?.code ?? 'unanswered'));
    b.write(_f('remark', response.remark));
    b.write(_f('photoCount', response.photos.length));
    for (final photo in response.photos) {
      b.write(_f('photoId', photo.id));
      b.write(_f('photoTakenAt', photo.takenAt.toUtc().toIso8601String()));
      b.write(_f('photoCaption', photo.caption));
      b.write(_f('photoMime', photo.mimeType));
      b.write(_f('photoBytesSha256', sha256Hex(photo.bytesBase64)));
    }
  }

  final signature = entry.signature;
  b.write(_f('signed', signature == null ? 'none' : 'yes'));
  if (signature != null) {
    b.write(_f('signerName', signature.signerName));
    b.write(_f('signerRole', signature.signerRole));
    b.write(_f('signedAt', signature.signedAt.toUtc().toIso8601String()));
    b.write(_f('padWidth', signature.padWidth));
    b.write(_f('padHeight', signature.padHeight));
    final strokes = StringBuffer();
    for (final stroke in signature.strokes) {
      strokes.write('|');
      for (final point in stroke) {
        strokes.write('${point.x},${point.y};');
      }
    }
    b.write(_f('strokesSha256', sha256Hex(strokes.toString())));
  }

  b.write(_f('notes', entry.notes));
  return b.toString();
}

/// The canonical forms this build knows how to hash, by version tag.
const Set<String> knownCanonicalVersions = <String>{
  inspectionCanonicalVersionV1,
};

/// The hash an entry should carry, given the hash before it.
///
/// Throws [ArgumentError] for a canonical version this build does not know, so
/// a caller cannot get a plausible-looking hash out of an unknown form.
String hashForInspection(Inspection entry, String prevHash) {
  if (entry.canonicalVersion != inspectionCanonicalVersionV1) {
    throw ArgumentError.value(
      entry.canonicalVersion,
      'canonicalVersion',
      'this build only knows $inspectionCanonicalVersionV1',
    );
  }
  return sha256Hex(_canonicalV1(entry, prevHash));
}

/// How a chain came out.
enum ChainStatus {
  /// Nothing filed yet. Not a pass and not a failure.
  empty,

  /// Every entry re-hashes to the hash it carries, and every link matches.
  intact,

  /// An entry does not match. [ChainVerification.brokenIndex] says which.
  broken,

  /// At least one entry was written under a canonical form this build does not
  /// know, so this build cannot say whether it is intact. **Never reported as
  /// intact**, because "I cannot check" is not "it is fine".
  unverifiable,
}

/// The result of re-walking the chain.
class ChainVerification {
  const ChainVerification({
    required this.status,
    required this.entryCount,
    required this.headHash,
    this.brokenIndex,
    this.brokenId,
    this.brokenDate,
    this.reason = '',
  });

  final ChainStatus status;
  final int entryCount;

  /// The hash of the last entry as stored. Worth sending to the client.
  final String headHash;

  /// 0-based position of the first entry that does not check out.
  final int? brokenIndex;

  /// Id of that entry, so it can be opened and looked at.
  final String? brokenId;

  /// Its inspection date, which is how a person refers to it.
  final InspectionDate? brokenDate;

  final String reason;

  bool get isIntact => status == ChainStatus.intact;

  /// Anything a person must be told about, loudly.
  bool get needsAttention =>
      status == ChainStatus.broken || status == ChainStatus.unverifiable;

  /// One line for the top of a screen or a printed report.
  String get headline => switch (status) {
    ChainStatus.empty => 'No inspections filed yet.',
    ChainStatus.intact =>
      'Chain intact across $entryCount inspection(s). '
          'Head ${shortHead(headHash)}.',
    ChainStatus.broken =>
      'CHAIN BROKEN at entry ${(brokenIndex ?? 0) + 1} of $entryCount '
          '(${brokenDate?.label ?? 'unknown date'}): $reason',
    ChainStatus.unverifiable =>
      'CHAIN CANNOT BE VERIFIED by this version of the app at entry '
          '${(brokenIndex ?? 0) + 1} of $entryCount: $reason',
  };
}

/// The first 12 characters of a hash, for printing. Enough to compare by eye;
/// the full hash is always available on the report.
String shortHead(String hash) =>
    hash.length <= 12 ? hash : hash.substring(0, 12);

/// Re-walks the whole chain and names the first entry that does not check out.
///
/// Three different failures, all reported as failures:
/// * the stored `prevHash` does not match the previous entry's hash (an entry
///   was removed from the middle, inserted, or the order changed);
/// * the recomputed hash does not match the stored `entryHash` (the content of
///   that entry changed after it was filed);
/// * the entry was written under a canonical form this build does not know.
ChainVerification verifyRegisterChain(Register register) {
  final entries = register.inspections;
  if (entries.isEmpty) {
    return const ChainVerification(
      status: ChainStatus.empty,
      entryCount: 0,
      headHash: chainGenesis,
    );
  }

  var prev = chainGenesis;
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];

    if (!knownCanonicalVersions.contains(entry.canonicalVersion)) {
      return ChainVerification(
        status: ChainStatus.unverifiable,
        entryCount: entries.length,
        headHash: register.headHash,
        brokenIndex: i,
        brokenId: entry.id,
        brokenDate: entry.inspectionDate,
        reason:
            'it was written in canonical form "${entry.canonicalVersion}", '
            'which this build does not know how to hash',
      );
    }

    if (entry.prevHash != prev) {
      return ChainVerification(
        status: ChainStatus.broken,
        entryCount: entries.length,
        headHash: register.headHash,
        brokenIndex: i,
        brokenId: entry.id,
        brokenDate: entry.inspectionDate,
        reason:
            'it points back at ${shortHead(entry.prevHash)} but the entry '
            'before it hashes to ${shortHead(prev)}, so an inspection was '
            'removed, inserted or moved',
      );
    }

    final expected = hashForInspection(entry, prev);
    if (entry.entryHash != expected) {
      return ChainVerification(
        status: ChainStatus.broken,
        entryCount: entries.length,
        headHash: register.headHash,
        brokenIndex: i,
        brokenId: entry.id,
        brokenDate: entry.inspectionDate,
        reason:
            'its contents hash to ${shortHead(expected)} but it carries '
            '${shortHead(entry.entryHash)}, so this inspection was changed '
            'after it was filed',
      );
    }

    prev = entry.entryHash;
  }

  return ChainVerification(
    status: ChainStatus.intact,
    entryCount: entries.length,
    headHash: register.headHash,
  );
}
