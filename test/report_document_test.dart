import 'package:flutter_test/flutter_test.dart';
import 'package:inspection_checklist/domain/dates.dart';
import 'package:inspection_checklist/domain/inspection.dart';
import 'package:inspection_checklist/domain/register.dart';
import 'package:inspection_checklist/domain/report_document.dart';
import 'package:inspection_checklist/domain/template.dart';

import 'support.dart';

/// The report is what somebody else relies on, so these tests are about what
/// it must say out loud: how many items were actually answered, which ones
/// were not, why anything was called not applicable, and exactly what the
/// signature is worth.
void main() {
  final printedAt = DateTime(2026, 3, 12, 9, 30);

  String reportFor(Inspection entry, Register register) =>
      reportHtml(entry, register, printedAt: printedAt);

  group('the counts are on the face of the report', () {
    test('an incomplete inspection is stamped INCOMPLETE with the counts', () {
      final register = chainedRegister(1);
      final html = reportFor(register.inspections.first, register);

      expect(html, contains('INCOMPLETE'));
      expect(
        html,
        contains(
          '3 of 4 items answered: 2 pass, 0 fail, 1 not applicable, '
          '1 NOT ANSWERED',
        ),
      );
      // The item nobody answered is named, not just counted.
      expect(html, contains('Items nobody answered'));
      expect(html, contains('2.2  Door interlock operates'));
      expect(html, contains('NOT ANSWERED'));
    });

    test('a complete inspection still prints the whole breakdown', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        responses: mixedResponses(answerLast: true),
      );
      final html = reportFor(entry, Register.empty.appended(entry));

      expect(html, contains('FAILURES RECORDED'));
      expect(
        html,
        contains('4 of 4 items answered: 2 pass, 1 fail, 1 not applicable'),
      );
      expect(html, isNot(contains('NOT ANSWERED')));
    });

    test('a template with no items says nothing was inspected', () {
      const empty = ChecklistTemplate(id: 't-0', title: 'Empty', version: 1);
      final entry = sealedInspection(
        prevHash: chainGenesis,
        template: empty,
        responses: const <ItemResponse>[],
      );
      final html = reportFor(entry, Register.empty.appended(entry));

      expect(html, contains('NOTHING INSPECTED'));
      expect(html, contains('no sections and no items'));
    });
  });

  group('not applicable always carries its reason', () {
    test('the reason is printed next to the item', () {
      final register = chainedRegister(1);
      final html = reportFor(register.inspections.first, register);
      expect(html, contains('NOT APPLICABLE'));
      expect(html, contains('no lamps fitted on this panel type'));
    });

    test('an NA with no reason is marked NO REASON GIVEN', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        responses: const <ItemResponse>[
          ItemResponse(itemId: 'it-1', result: ItemResult.pass),
          ItemResponse(itemId: 'it-2', result: ItemResult.pass),
          ItemResponse(itemId: 'it-3', result: ItemResult.notApplicable),
          ItemResponse(itemId: 'it-4', result: ItemResult.pass),
        ],
      );
      final html = reportFor(entry, Register.empty.appended(entry));

      expect(html, contains('NO REASON GIVEN'));
      expect(html, contains('not applicable with no reason given'));
    });
  });

  group('the two dates are separate and labelled', () {
    test(
      'both are printed, and the recording time says where it came from',
      () {
        final register = chainedRegister(1);
        final html = reportFor(register.inspections.first, register);

        expect(html, contains('Inspection date (asserted by the inspector)'));
        expect(
          html,
          contains(
            'Recorded (device clock, set when the inspection was filed)',
          ),
        );
        expect(html, contains('10 Mar 2026'));
      },
    );

    test('a late filing is said on the report', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        inspectionDate: const InspectionDate(2026, 3, 10),
        recordedAt: DateTime(2026, 3, 15, 8),
      );
      final html = reportFor(entry, Register.empty.appended(entry));
      expect(html, contains('5 day(s) after the inspection date'));
    });
  });

  group('the signature is described honestly', () {
    test('the caveat is printed in full, with the name, role and time', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        signature: testSignature(),
      );
      final html = reportFor(entry, Register.empty.appended(entry));

      expect(html, contains('Signed by (typed in, not verified)'));
      expect(html, contains('A. Dela Cruz'));
      expect(html, contains('client representative'));
      expect(html, contains('Signed at (device clock)'));
      expect(html, contains('10 Mar 2026 16:25'));
      expect(html, contains('does not verify who they are'));
      expect(html, contains('not a digital signature'));
      expect(html, contains('legally binding'));
    });

    test('it is never called verified, certified or legally binding', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        signature: testSignature(),
      );
      final html = reportFor(
        entry,
        Register.empty.appended(entry),
      ).toLowerCase();

      for (final claim in <String>[
        'verified signature',
        'signature verified',
        'certified signature',
        'legally binding signature',
        'digitally signed',
        'signature is legally',
      ]) {
        expect(html.contains(claim), isFalse, reason: 'claims "$claim"');
      }
      // The only places those words appear are in the sentence that denies
      // them.
      expect(html, contains('nothing here makes it legally binding'));
    });

    test('the strokes are drawn inline, fetching nothing', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        signature: testSignature(),
      );
      final html = reportFor(entry, Register.empty.appended(entry));

      expect(html, contains('<svg viewBox="0 0 600 200"'));
      expect(html, contains('<polyline points="10,80 40,30 70,90"'));
    });

    test('an unsigned inspection says nobody signed', () {
      final register = chainedRegister(1);
      final html = reportFor(register.inspections.first, register);
      expect(html, contains('Nobody signed this inspection on the device'));
    });

    test('the signature block carries the counts it belongs to', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        signature: testSignature(),
      );
      final html = reportFor(entry, Register.empty.appended(entry));
      final block = html.substring(html.indexOf('<div class="sigblock">'));
      // Inside the same unbreakable box as the signature: a signature page
      // separated from the rest still says what was signed.
      expect(block, contains('class="recap"'));
      expect(block, contains('INCOMPLETE'));
      expect(block, contains('3 of 4 items answered'));
    });
  });

  group('the page is print-ready and self-contained', () {
    test('A4 page box, unbreakable rows, repeating headers', () {
      final register = chainedRegister(1);
      final html = reportFor(register.inspections.first, register);

      expect(html, contains('@page { size: A4; margin: 14mm; }'));
      expect(
        html,
        contains('tr { break-inside: avoid; page-break-inside: avoid; }'),
      );
      expect(html, contains('thead { display: table-header-group; }'));
      expect(html, contains('.sigblock'));
      expect(printCss, contains('max-height: 85mm'));
    });

    test('it fetches nothing: no stylesheet, font, script or remote image', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        signature: testSignature(),
        responses: <ItemResponse>[
          ItemResponse(
            itemId: 'it-1',
            result: ItemResult.pass,
            remark: '0.2 ohm',
            photos: <InspectionPhoto>[testPhoto(caption: 'gland plate')],
          ),
        ],
      );
      final html = reportFor(entry, Register.empty.appended(entry));

      expect(html, contains('<style>'));
      expect(html, isNot(contains('<link')));
      expect(html, isNot(contains('<script')));
      // The only URL in the page is the SVG namespace, which is an identifier
      // a parser never fetches. Take it out and nothing resembling a URL is
      // left.
      final withoutNamespace = html.replaceAll(
        'xmlns="http://www.w3.org/2000/svg"',
        '',
      );
      expect(withoutNamespace, isNot(contains('http://')));
      expect(withoutNamespace, isNot(contains('https://')));
      expect(html, contains('src="data:image/jpeg;base64,'));
    });

    test('photographs print with the item they are evidence for', () {
      final entry = sealedInspection(
        prevHash: chainGenesis,
        responses: <ItemResponse>[
          ItemResponse(
            itemId: 'it-4',
            result: ItemResult.fail,
            remark: 'interlock sticks',
            photos: <InspectionPhoto>[testPhoto(caption: 'door edge')],
          ),
        ],
      );
      final html = reportFor(entry, Register.empty.appended(entry));

      expect(html, contains('<figure'));
      expect(html, contains('alt="evidence for 2.2"'));
      expect(html, contains('door edge'));
      expect(html, contains('by the device clock'));
    });
  });

  group('the footer places the entry and owns the chain limits', () {
    test('serial, hashes, head and entry count are printed', () {
      final register = chainedRegister(3);
      final entry = register.inspections[1];
      final html = reportFor(entry, register);

      expect(html, contains('Entry 2 of 3 in this register'));
      expect(html, contains('entry sha256 ${entry.entryHash}'));
      expect(html, contains('previous entry sha256 ${entry.prevHash}'));
      expect(html, contains('register head sha256 ${register.headHash}'));
      expect(html, contains('canonical form inspection-entry-v1'));
      expect(html, contains('Chain intact across 3'));
    });

    test('it says what the chain cannot catch', () {
      final register = chainedRegister(2);
      final html = reportFor(register.inspections.first, register);

      expect(html, contains('deleting entries from the <b>end</b>'));
      expect(html, contains('says nothing about who wrote an entry'));
      expect(html, contains('append-only'));
    });

    test('a broken chain is said on the report, not hidden', () {
      final register = chainedRegister(2);
      final tampered = Register(
        inspections: <Inspection>[
          register.inspections.first,
          register.inspections.last,
          sealedInspection(id: 'i-9', prevHash: 'not-the-head'),
        ],
      );
      final html = reportFor(register.inspections.first, tampered);
      expect(html, contains('CHAIN BROKEN at entry 3 of 3'));
    });

    test('it names the checklist version the inspection was run on', () {
      final register = chainedRegister(1);
      final html = reportFor(register.inspections.first, register);

      expect(html, contains('Panel handover check v1'));
      expect(html, contains('as it stood when this inspection was run'));
    });
  });

  group('a correction and the entry it replaces both say so', () {
    test('the correction names what it supersedes and why', () {
      final first = sealedInspection(id: 'i-1', prevHash: chainGenesis);
      final second = sealedInspection(
        id: 'i-2',
        prevHash: first.entryHash,
        supersedesId: 'i-1',
        supersedeReason: 'earth reading transposed',
      );
      final register = Register.empty.appended(first).appended(second);

      final correction = reportFor(second, register);
      expect(correction, contains('This report supersedes'));
      expect(correction, contains('earth reading transposed'));
      expect(correction, contains('has not been deleted or changed'));

      final superseded = reportFor(first, register);
      expect(superseded, contains('SUPERSEDED'));
      expect(superseded, contains('read the later one'));
    });
  });

  test('everything a user typed is escaped', () {
    final entry = sealedInspection(
      prevHash: chainGenesis,
      siteLabel: '<script>alert("x")</script>',
      responses: const <ItemResponse>[
        ItemResponse(
          itemId: 'it-1',
          result: ItemResult.fail,
          remark: 'bolt & bracket <loose>',
        ),
      ],
    );
    final html = reportFor(entry, Register.empty.appended(entry));

    expect(html, contains('&lt;script&gt;'));
    expect(html, contains('bolt &amp; bracket &lt;loose&gt;'));
    expect(html, isNot(contains('<script>alert')));
  });
}
