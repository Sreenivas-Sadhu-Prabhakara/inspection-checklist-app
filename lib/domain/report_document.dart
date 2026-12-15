/// The printable inspection report: one self-contained HTML page per filed
/// inspection.
///
/// "Auto-generate a signed PDF" is done by the browser, not by this app. The
/// app writes a single HTML page with the print rules in it - A4 page box, no
/// checklist row allowed to split across a page break, repeating table
/// headers, photographs that cannot grow wider than the text, and a signature
/// block that cannot be separated from the counts it belongs to - and hands it
/// over. The user opens it and presses Print, choosing Save as PDF. No PDF
/// library to keep in step with the screen, and a report the client can also
/// simply read in a browser.
///
/// The page fetches nothing: no stylesheet, no font, no script, and the
/// photographs and the signature are inside the document (a `data:` URI and an
/// inline SVG). Open it on a laptop with no network and it looks the same.
///
/// The report renders **the template snapshot the inspection was run on**,
/// never the live template. See `template.dart`.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dates.dart';
import 'inspection.dart';
import 'register.dart';
import 'summary.dart';
import 'template.dart';

/// Escapes text for HTML. Everything a user typed goes through this.
String esc(String raw) => raw
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// The print stylesheet. Kept in one place so a layout fix cannot land on the
/// screen and miss the paper.
///
/// Measured at A4 in a real browser (see the README): 210mm wide less two 14mm
/// margins leaves 182mm of column, and 297mm less the same leaves 269mm of
/// page. Nothing in this stylesheet is allowed to produce a block taller than
/// that page box, because a block taller than the page has to split however
/// firmly it says not to.
const String printCss = '''
  @page { size: A4; margin: 14mm; }
  *, *::before, *::after { box-sizing: border-box; }
  html { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
  body {
    font: 10.5pt/1.45 "Helvetica Neue", Helvetica, Arial, sans-serif;
    color: #111; margin: 0; max-width: 182mm;
  }
  h1 { font-size: 15pt; margin: 0 0 2mm; }
  h2 {
    font-size: 11.5pt; margin: 6mm 0 2mm; padding-bottom: 1mm;
    border-bottom: 1.5pt solid #111;
    break-after: avoid; page-break-after: avoid;
  }
  h3 {
    font-size: 10.5pt; margin: 4mm 0 1mm;
    break-after: avoid; page-break-after: avoid;
  }
  p { margin: 0 0 2mm; }
  .sub { color: #444; font-size: 9pt; }
  .idblock {
    font-family: "SFMono-Regular", Consolas, monospace; font-size: 8pt;
    word-break: break-all;
  }
  table { border-collapse: collapse; width: 100%; margin: 0 0 3mm; }
  th, td {
    border: 0.5pt solid #999; padding: 1.4mm 2mm; text-align: left;
    vertical-align: top;
  }
  th { background: #eee; font-weight: 600; }
  tr { break-inside: avoid; page-break-inside: avoid; }
  thead { display: table-header-group; }
  td.res { white-space: nowrap; font-weight: 700; width: 32mm; }
  td.ref { white-space: nowrap; width: 18mm; }
  tr.fail td.res { color: #8a1c1c; }
  tr.unanswered td { background: #fdf0f0; }
  tr.unanswered td.res { color: #8a1c1c; }
  tr.na td.res { color: #8a5a1c; }
  .banner {
    border: 1.5pt solid #111; padding: 2.5mm 3mm; margin: 0 0 4mm;
    break-inside: avoid; page-break-inside: avoid;
  }
  .banner.bad { background: #fde8e8; border-color: #8a1c1c; }
  .banner.warn { background: #fdf4e8; border-color: #8a5a1c; }
  .banner.ok { background: #eaf5ec; border-color: #1c6b2f; }
  .banner b.stamp { display: block; font-size: 13pt; margin-bottom: 1mm; }
  .caveat { color: #444; font-size: 8.5pt; margin: 0 0 3mm; }
  ul { margin: 0 0 3mm; padding-left: 5mm; }
  li { margin-bottom: 1.5mm; break-inside: avoid; page-break-inside: avoid; }
  li .lv { font-weight: 700; }
  li.severe .lv { color: #8a1c1c; }
  li.warning .lv { color: #8a5a1c; }
  .photos { font-size: 0; margin: 0 0 2mm; }
  figure {
    display: inline-block; width: 48%; margin: 0 4% 3mm 0; padding: 0;
    vertical-align: top; font-size: 9pt;
    break-inside: avoid; page-break-inside: avoid;
  }
  figure.even { margin-right: 0; }
  figure img {
    display: block; width: 100%; max-width: 100%; height: auto;
    /* A photograph is capped at a third of the page box as well as at the
       column width: a tall portrait photo that filled a page would force the
       figure to split however firmly it says not to. */
    max-height: 85mm; object-fit: contain;
    border: 0.5pt solid #999;
  }
  figcaption { margin-top: 1mm; }
  .sigblock {
    border: 1pt solid #111; padding: 3mm; margin: 4mm 0 0;
    break-inside: avoid; page-break-inside: avoid;
  }
  .sigblock .recap {
    font-weight: 700; margin: 0 0 2mm; padding-bottom: 1.5mm;
    border-bottom: 0.5pt solid #999;
  }
  .sigbox {
    border: 0.5pt solid #999; background: #fff; width: 90mm; height: 30mm;
    margin: 0 0 2mm; padding: 1mm;
  }
  .sigbox svg { display: block; width: 100%; height: 100%; }
  footer {
    margin-top: 6mm; padding-top: 2mm; border-top: 0.5pt solid #999;
    font-size: 8.5pt; color: #333;
    break-inside: avoid; page-break-inside: avoid;
  }
  @media screen {
    body { margin: 16px auto; padding: 0 16px; }
  }
''';

String _pair(String label, String value) =>
    value.trim().isEmpty ? '' : '<b>${esc(label)}:</b> ${esc(value)}<br>';

/// The signature strokes as an inline SVG, scaled to the pad they were drawn
/// on. No image encoder and no dependency: the strokes are already a list of
/// integer points.
String signatureSvg(CapturedSignature signature) {
  final b = StringBuffer();
  b.write(
    '<svg viewBox="0 0 ${signature.padWidth} ${signature.padHeight}" '
    'preserveAspectRatio="xMidYMid meet" xmlns="http://www.w3.org/2000/svg" '
    'role="img" aria-label="captured signature">',
  );
  for (final stroke in signature.strokes) {
    if (stroke.isEmpty) continue;
    final points = stroke.map((p) => '${p.x},${p.y}').join(' ');
    b.write(
      '<polyline points="$points" fill="none" stroke="#111" '
      'stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>',
    );
  }
  b.write('</svg>');
  return b.toString();
}

/// Builds the whole printable report for one filed inspection.
///
/// [printedAt] is passed in rather than read from the clock here so the
/// function stays pure and testable; the UI passes `DateTime.now()`.
String reportHtml(
  Inspection entry,
  Register register, {
  required DateTime printedAt,
}) {
  final summary = InspectionSummary.of(entry.template, entry.responses);
  final findings = findingsFor(entry);
  final chain = verifyRegisterChain(register);
  final serial = register.serialOf(entry.id);
  final superseder = register.supersederOf(entry.id);
  final b = StringBuffer();

  b.writeln('<!doctype html>');
  b.writeln('<html lang="en"><head><meta charset="utf-8">');
  b.writeln(
    '<meta name="viewport" content="width=device-width, initial-scale=1">',
  );
  b.writeln(
    '<title>Inspection ${esc(entry.inspectionDate.iso)} - '
    '${esc(entry.template.versionedTitle)}</title>',
  );
  b.writeln('<style>$printCss</style>');
  b.writeln('</head><body>');

  // ---- heading ------------------------------------------------------------
  b.writeln('<h1>Inspection report - ${esc(entry.inspectionDate.label)}</h1>');
  b.writeln(
    '<p class="sub">'
    '${_pair('Checklist', entry.template.versionedTitle)}'
    '${_pair('Checklist reference', entry.template.reference)}'
    '${_pair('Inspected', entry.siteLabel)}'
    '${_pair('Inspection firm', register.organisationName)}'
    '</p>',
  );

  // ---- the banner: the first thing a reader must see ----------------------
  final bannerClass = switch (summary.verdict) {
    CoverageVerdict.noItems => 'bad',
    CoverageVerdict.incomplete => 'bad',
    CoverageVerdict.failuresRecorded => 'warn',
    CoverageVerdict.answeredNoFailures => 'ok',
  };
  b.writeln('<div class="banner $bannerClass">');
  b.writeln('<b class="stamp">${esc(summary.stamp)}</b>');
  b.writeln('<p><b>${esc(summary.countsLine)}</b></p>');
  b.writeln(
    '<p>'
    '<b>Inspection date (asserted by the inspector):</b> '
    '${esc(entry.inspectionDate.label)}<br>'
    '<b>Recorded (device clock, set when the inspection was filed):</b> '
    '${esc(stampLabel(entry.recordedAt))}<br>'
    '<b>Inspected by:</b> '
    '${esc(entry.inspectorName.isEmpty ? 'not stated' : entry.inspectorName)}'
    '${entry.inspectorRole.isEmpty ? '' : ' (${esc(entry.inspectorRole)})'}'
    '</p>',
  );
  b.writeln(
    '<p class="caveat">The inspection date is what the inspector says this '
    'report is about. The recording time is taken from the device clock '
    'inside the app at the moment of filing and cannot be typed in; the app '
    'refuses an inspection dated in the future. "Not answered" means nobody '
    'answered that item: it is not a pass and not a not-applicable.</p>',
  );
  if (entry.isCorrection) {
    final target = register.inspectionById(entry.supersedesId ?? '');
    b.writeln(
      '<p><b>This report supersedes</b> the inspection filed'
      '${target == null ? '' : ' for ${esc(target.inspectionDate.label)} at '
                '${esc(stampLabel(target.recordedAt))}'}'
      '. Reason: ${esc(entry.supersedeReason.isEmpty ? 'none given' : entry.supersedeReason)}. '
      'The superseded report has not been deleted or changed; it is still in '
      'the register.</p>',
    );
  }
  if (superseder != null) {
    b.writeln(
      '<p><b>SUPERSEDED.</b> A later inspection filed '
      '${esc(stampLabel(superseder.recordedAt))} replaces this one. Reason '
      'given: ${esc(superseder.supersedeReason.isEmpty ? 'none' : superseder.supersedeReason)}. '
      'This report is kept because the register is append-only; read the '
      'later one.</p>',
    );
  }
  b.writeln('</div>');

  // ---- findings -----------------------------------------------------------
  b.writeln('<section><h2>Findings on this report</h2>');
  if (findings.isEmpty) {
    b.writeln(
      '<p>Nothing to flag about how this report was recorded. That is a '
      'statement about the record, not about the thing inspected: read the '
      'items below.</p>',
    );
  } else {
    b.writeln('<ul>');
    for (final finding in findings) {
      b.writeln(
        '<li class="${finding.level.name}"><span class="lv">'
        '${esc(finding.levelLabel)}:</span> ${esc(finding.text)}</li>',
      );
    }
    b.writeln('</ul>');
  }

  // Name the unanswered items. A count a reader cannot act on is half a
  // finding.
  if (summary.unanswered > 0) {
    b.writeln('<h3>Items nobody answered</h3>');
    b.writeln('<ul>');
    for (final itemId in summary.unansweredItemIds) {
      final item = entry.template.itemById(itemId);
      final section = entry.template.sectionOfItem(itemId);
      b.writeln(
        '<li>${esc(section == null ? '' : '${section.title}: ')}'
        '${esc(item?.label ?? itemId)}</li>',
      );
    }
    b.writeln('</ul>');
  }
  b.writeln('</section>');

  // ---- the checklist itself ----------------------------------------------
  b.writeln('<section><h2>Checklist</h2>');
  if (entry.template.sections.isEmpty) {
    b.writeln(
      '<p><b>The template snapshot in this entry has no sections and no '
      'items.</b> Nothing was inspected.</p>',
    );
  }
  for (final section in entry.template.sections) {
    b.writeln('<h3>${esc(section.title)}</h3>');
    if (section.items.isEmpty) {
      b.writeln('<p class="caveat">No items in this section.</p>');
      continue;
    }
    b.writeln('<table>');
    b.writeln(
      '<thead><tr><th class="ref">Ref</th><th>Item</th>'
      '<th class="res">Result</th><th>Remark</th></tr></thead><tbody>',
    );
    for (final item in section.items) {
      final response = entry.responseFor(item.id);
      final rowClass = response == null || !response.isAnswered
          ? 'unanswered'
          : switch (response.result!) {
              ItemResult.pass => 'pass',
              ItemResult.fail => 'fail',
              ItemResult.notApplicable => 'na',
            };
      final remark = response?.remark.trim() ?? '';
      final needsReason =
          response != null &&
          (response.isUnexplainedNotApplicable || response.isUnexplainedFail);
      b.writeln('<tr class="$rowClass">');
      b.writeln('<td class="ref">${esc(item.ref)}</td>');
      b.writeln(
        '<td>${esc(item.text)}'
        '${item.guidance.trim().isEmpty ? '' : '<br><span class="caveat">${esc(item.guidance)}</span>'}'
        '</td>',
      );
      b.writeln(
        '<td class="res">${esc(response?.resultLabel ?? 'NOT ANSWERED')}</td>',
      );
      b.writeln(
        '<td>${remark.isEmpty ? (needsReason ? '<b>NO REASON GIVEN</b>' : '') : esc(remark)}</td>',
      );
      b.writeln('</tr>');
    }
    b.writeln('</tbody></table>');

    // Photographs for this section's items, after its table, so a row stays
    // one row.
    final withPhotos = <(TemplateItem, InspectionPhoto)>[
      for (final item in section.items)
        for (final photo in entry.responseFor(item.id)?.photos ?? const [])
          (item, photo),
    ];
    if (withPhotos.isNotEmpty) {
      b.writeln('<div class="photos">');
      for (var i = 0; i < withPhotos.length; i++) {
        final (item, photo) = withPhotos[i];
        b.writeln('<figure${i.isOdd ? ' class="even"' : ''}>');
        b.writeln(
          '<img src="${photo.dataUri}" alt="evidence for '
          '${esc(item.ref.isEmpty ? item.text : item.ref)}">',
        );
        b.writeln(
          '<figcaption>${esc(item.ref.isEmpty ? item.text : item.ref)} - '
          '${esc(photo.caption.isEmpty ? 'no caption' : photo.caption)}<br>'
          '<span class="caveat">taken ${esc(stampLabel(photo.takenAt))} by '
          'the device clock</span></figcaption>',
        );
        b.writeln('</figure>');
      }
      b.writeln('</div>');
    }
  }
  b.writeln('</section>');

  if (entry.notes.trim().isNotEmpty) {
    b.writeln('<section><h2>Inspector\'s notes</h2>');
    b.writeln('<p>${esc(entry.notes)}</p></section>');
  }

  // ---- signature ----------------------------------------------------------
  // The block carries the stamp and the counts with it, inside the same
  // unbreakable box, so a signature page that gets separated from the rest
  // still says what was signed.
  b.writeln('<section><h2>Signature</h2>');
  b.writeln('<div class="sigblock">');
  b.writeln(
    '<p class="recap">${esc(summary.stamp)} - ${esc(summary.countsLine)}</p>',
  );
  final signature = entry.signature;
  if (signature == null) {
    b.writeln(
      '<p>Nobody signed this inspection on the device. No signature was '
      'captured and none is shown.</p>',
    );
  } else {
    b.writeln('<div class="sigbox">${signatureSvg(signature)}</div>');
    b.writeln(
      '<p>'
      '<b>Signed by (typed in, not verified):</b> '
      '${esc(signature.signerName.isEmpty ? 'not stated' : signature.signerName)}<br>'
      '<b>Role (typed in, not verified):</b> '
      '${esc(signature.signerRole.isEmpty ? 'not stated' : signature.signerRole)}<br>'
      '<b>Signed at (device clock):</b> '
      '${esc(stampLabel(signature.signedAt))}'
      '</p>',
    );
    if (!signature.hasMarks) {
      b.writeln('<p><b>The signature pad was empty.</b></p>');
    }
    b.writeln('<p class="caveat">${esc(signatureCaveat)}</p>');
  }
  b.writeln('</div></section>');

  // ---- footer: where this entry sits, and what the chain cannot catch ------
  b.writeln('<footer>');
  b.writeln(
    '<p class="idblock">Entry ${serial == 0 ? '?' : serial} of '
    '${register.inspections.length} in this register'
    ' &middot; entry id ${esc(entry.id)}<br>'
    'entry sha256 ${esc(entry.entryHash)}<br>'
    'previous entry sha256 ${esc(entry.prevHash)}<br>'
    'register head sha256 ${esc(chain.headHash)} '
    '(${chain.entryCount} entries) at print time<br>'
    'canonical form ${esc(entry.canonicalVersion)}</p>',
  );
  b.writeln('<p><b>Chain at print time:</b> ${esc(chain.headline)}</p>');
  b.writeln(
    '<p class="caveat">This register is append-only: a filed inspection is '
    'never edited or deleted, and a correction is a new entry that names the '
    'one it supersedes. Each entry carries the sha256 of the entry before it '
    'and of its own contents, including the checklist wording it was run on, '
    'every answer, a digest of every photograph and of the signature strokes. '
    'A verify operation re-walks the chain and names the entry where it '
    'breaks. What that does not catch: deleting entries from the <b>end</b> '
    'of the register still verifies, which is why this report prints the head '
    'hash and the entry count - keep them. The chain says nothing about who '
    'wrote an entry and nothing about whether what it says is true.</p>',
  );
  b.writeln(
    '<p class="caveat">This report renders the checklist '
    '<b>as it stood when this inspection was run</b> '
    '(${esc(entry.template.versionedTitle)}). Later edits to the checklist do '
    'not change it. Printed ${esc(stampLabel(printedAt))} from the device '
    'that holds the register. Produced with the Open MSME inspection '
    'checklist app; the app makes no network calls and no part of this '
    'inspection has left the device.</p>',
  );
  b.writeln('</footer>');

  b.writeln('</body></html>');
  return b.toString();
}
