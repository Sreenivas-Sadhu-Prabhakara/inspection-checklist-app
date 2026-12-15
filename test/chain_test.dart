import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inspection_checklist/domain/dates.dart';
import 'package:inspection_checklist/domain/inspection.dart';
import 'package:inspection_checklist/domain/register.dart';
import 'package:inspection_checklist/domain/template.dart';

import 'support.dart';

/// The chain, proven the only way worth proving it: by mutating a **stored**
/// entry - serialising the register, editing the JSON, reading it back - and
/// checking that verify names the entry that changed.
void main() {
  group('an intact register verifies', () {
    test('and says how many entries and what the head is', () {
      final register = chainedRegister(3);
      final result = verifyRegisterChain(register);

      expect(result.status, ChainStatus.intact);
      expect(result.isIntact, isTrue);
      expect(result.needsAttention, isFalse);
      expect(result.entryCount, 3);
      expect(result.headHash, register.inspections.last.entryHash);
      expect(result.headline, contains('Chain intact across 3'));
    });

    test('an empty register is empty, which is neither pass nor failure', () {
      final result = verifyRegisterChain(Register.empty);
      expect(result.status, ChainStatus.empty);
      expect(result.isIntact, isFalse);
      expect(result.needsAttention, isFalse);
      expect(result.headHash, chainGenesis);
    });

    test('the first entry points at a tagged genesis, not an empty string', () {
      expect(chainGenesis, 'inspection-chain-genesis-v1');
      expect(chainedRegister(1).inspections.first.prevHash, chainGenesis);
    });
  });

  group('mutating a stored entry breaks the chain at that entry', () {
    /// Serialises the register, hands the decoded document to [edit], and
    /// reads it back. This is what an attacker with the device has: the
    /// stored document, not the objects in memory.
    Register reloadWithEdit(
      Register register,
      void Function(Map<String, dynamic> document) edit,
    ) {
      final document =
          jsonDecode(jsonEncode(register.toJson())) as Map<String, dynamic>;
      edit(document);
      return Register.fromJson(document);
    }

    test('changing a remark on a stored answer is found and named', () {
      final register = chainedRegister(3);
      final tampered = reloadWithEdit(register, (document) {
        final entries = document['inspections'] as List<dynamic>;
        final second = entries[1] as Map<String, dynamic>;
        final responses = second['responses'] as List<dynamic>;
        (responses[0] as Map<String, dynamic>)['remark'] = '0.9 ohm';
      });

      final result = verifyRegisterChain(tampered);
      expect(result.status, ChainStatus.broken);
      expect(result.brokenIndex, 1);
      expect(result.brokenId, 'i-2');
      expect(result.brokenDate, const InspectionDate(2026, 3, 11));
      expect(result.reason, contains('changed after it was filed'));
      expect(result.headline, contains('CHAIN BROKEN at entry 2 of 3'));
    });

    test('turning an unanswered item into a pass is found', () {
      final register = chainedRegister(2);
      final tampered = reloadWithEdit(register, (document) {
        final entries = document['inspections'] as List<dynamic>;
        final first = entries[0] as Map<String, dynamic>;
        final responses = first['responses'] as List<dynamic>;
        // it-4 was never answered; make it look like a pass.
        (responses[3] as Map<String, dynamic>)['result'] = 'pass';
      });

      expect(verifyRegisterChain(tampered).brokenIndex, 0);
    });

    test('rewording an item inside a stored template snapshot is found', () {
      final register = chainedRegister(2);
      final tampered = reloadWithEdit(register, (document) {
        final entries = document['inspections'] as List<dynamic>;
        final second = entries[1] as Map<String, dynamic>;
        final template = second['template'] as Map<String, dynamic>;
        final sections = template['sections'] as List<dynamic>;
        final items =
            (sections[0] as Map<String, dynamic>)['items'] as List<dynamic>;
        (items[0] as Map<String, dynamic>)['text'] = 'Earth continuity checked';
      });

      final result = verifyRegisterChain(tampered);
      expect(result.status, ChainStatus.broken);
      expect(result.brokenIndex, 1);
    });

    test('changing a photograph is found', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        responses: <ItemResponse>[
          ItemResponse(
            itemId: 'it-1',
            result: ItemResult.pass,
            remark: '0.2 ohm',
            photos: <InspectionPhoto>[testPhoto()],
          ),
        ],
      );
      final register = Register.empty.appended(entry);
      expect(verifyRegisterChain(register).status, ChainStatus.intact);

      final tampered = reloadWithEdit(register, (document) {
        final entries = document['inspections'] as List<dynamic>;
        final responses =
            (entries[0] as Map<String, dynamic>)['responses'] as List<dynamic>;
        final photos =
            (responses[0] as Map<String, dynamic>)['photos'] as List<dynamic>;
        (photos[0] as Map<String, dynamic>)['bytesBase64'] =
            '${tinyJpegBase64}AA';
      });
      expect(verifyRegisterChain(tampered).status, ChainStatus.broken);
    });

    test('changing a signature stroke is found', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        signature: testSignature(),
      );
      final register = Register.empty.appended(entry);
      expect(verifyRegisterChain(register).status, ChainStatus.intact);

      final tampered = reloadWithEdit(register, (document) {
        final entries = document['inspections'] as List<dynamic>;
        final signature =
            (entries[0] as Map<String, dynamic>)['signature']
                as Map<String, dynamic>;
        final strokes = signature['strokes'] as List<dynamic>;
        (strokes[0] as List<dynamic>)[0] = <int>[11, 80];
      });
      expect(verifyRegisterChain(tampered).status, ChainStatus.broken);
    });

    test('renaming the signer is found', () {
      final register = Register.empty.appended(
        sealedInspection(prevHash: chainGenesis, signature: testSignature()),
      );
      final tampered = reloadWithEdit(register, (document) {
        final entries = document['inspections'] as List<dynamic>;
        final signature =
            (entries[0] as Map<String, dynamic>)['signature']
                as Map<String, dynamic>;
        signature['signerName'] = 'Somebody Else';
      });
      expect(verifyRegisterChain(tampered).status, ChainStatus.broken);
    });

    test('removing an entry from the middle is found as a removal', () {
      final register = chainedRegister(3);
      final tampered = reloadWithEdit(register, (document) {
        (document['inspections'] as List<dynamic>).removeAt(1);
      });

      final result = verifyRegisterChain(tampered);
      expect(result.status, ChainStatus.broken);
      expect(result.brokenIndex, 1);
      expect(result.reason, contains('removed, inserted or moved'));
    });

    test('reordering two entries is found', () {
      final register = chainedRegister(3);
      final tampered = reloadWithEdit(register, (document) {
        final entries = document['inspections'] as List<dynamic>;
        final second = entries.removeAt(1);
        entries.add(second);
      });
      expect(verifyRegisterChain(tampered).status, ChainStatus.broken);
    });

    test('an entry dropped on read makes the chain break, not read clean', () {
      final register = chainedRegister(3);
      final tampered = reloadWithEdit(register, (document) {
        final entries = document['inspections'] as List<dynamic>;
        // No template snapshot: the entry cannot be read back at all.
        (entries[1] as Map<String, dynamic>).remove('template');
      });

      expect(tampered.inspections.length, 2);
      expect(verifyRegisterChain(tampered).status, ChainStatus.broken);
    });
  });

  group('the canonical form is version-tagged', () {
    test('the tag is in the hashed bytes', () {
      expect(inspectionCanonicalVersionV1, 'inspection-entry-v1');
      final entry = chainedRegister(1).inspections.first;
      expect(entry.canonicalVersion, inspectionCanonicalVersionV1);
      expect(knownCanonicalVersions, contains(inspectionCanonicalVersionV1));
    });

    test('an entry in an unknown form is unverifiable, never intact', () {
      final register = chainedRegister(2);
      final document =
          jsonDecode(jsonEncode(register.toJson())) as Map<String, dynamic>;
      final entries = document['inspections'] as List<dynamic>;
      (entries[1] as Map<String, dynamic>)['canonicalVersion'] =
          'inspection-entry-v2';
      final future = Register.fromJson(document);

      final result = verifyRegisterChain(future);
      expect(result.status, ChainStatus.unverifiable);
      expect(result.isIntact, isFalse);
      expect(result.needsAttention, isTrue);
      expect(result.brokenIndex, 1);
      expect(result.headline, contains('CANNOT BE VERIFIED'));
    });

    test('hashing an unknown form throws rather than guessing', () {
      final entry = chainedRegister(1).inspections.first;
      final future = Inspection(
        id: entry.id,
        template: entry.template,
        siteLabel: entry.siteLabel,
        inspectionDate: entry.inspectionDate,
        recordedAt: entry.recordedAt,
        inspectorName: entry.inspectorName,
        inspectorRole: entry.inspectorRole,
        responses: entry.responses,
        prevHash: entry.prevHash,
        entryHash: entry.entryHash,
        canonicalVersion: 'inspection-entry-v2',
      );
      expect(
        () => hashForInspection(future, chainGenesis),
        throwsArgumentError,
      );
    });
  });

  group('the canonical form cannot be confused by field contents', () {
    test('moving text across two fields changes the hash', () {
      final a = sealedInspection(
        prevHash: chainGenesis,
        siteLabel: 'Panel 3',
        inspectorName: 'R. Nair',
      );
      final b = sealedInspection(
        prevHash: chainGenesis,
        siteLabel: 'Panel 3R',
        inspectorName: '. Nair',
      );
      expect(a.entryHash, isNot(b.entryHash));
    });

    test('a newline in a remark cannot forge a field boundary', () {
      final a = sealedInspection(
        prevHash: chainGenesis,
        responses: const <ItemResponse>[
          ItemResponse(
            itemId: 'it-1',
            result: ItemResult.pass,
            remark: 'ok\nremark:4:fake',
          ),
        ],
      );
      final b = sealedInspection(
        prevHash: chainGenesis,
        responses: const <ItemResponse>[
          ItemResponse(itemId: 'it-1', result: ItemResult.pass, remark: 'ok'),
        ],
      );
      expect(a.entryHash, isNot(b.entryHash));
    });

    test('the template digest covers wording, refs and guidance', () {
      final base = testTemplate();
      final reworded = base.copyWith(
        sections: <TemplateSection>[
          base.sections.first.copyWith(
            items: <TemplateItem>[
              base.sections.first.items.first,
              const TemplateItem(
                id: 'it-2',
                ref: '1.2',
                text: 'Covers and barriers fitted',
                guidance: 'look behind the panel',
              ),
            ],
          ),
          base.sections.last,
        ],
      );
      expect(templateDigest(base), isNot(templateDigest(reworded)));
    });

    test('two different registers do not share a head hash', () {
      expect(chainedRegister(2).headHash, isNot(chainedRegister(3).headHash));
    });
  });
}
