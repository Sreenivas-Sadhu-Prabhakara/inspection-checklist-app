# Inspection Checklist App

Build inspection checklist templates, walk them on a phone or tablet with **pass / fail /
not applicable**, photographs and a signature, and print an A4 report for the client.
Everything stays on the device: no account, no server, no network calls at all.

Part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/) - open-source
software for micro and small businesses in India and the Philippines.
Explainer: <https://sreenivas-sadhu-prabhakara.github.io/inspection-checklist-app/>

## What it does

* **Checklist templates you write yourself**, in sections, each item with your own
  reference, the question, and the method or acceptance criterion. The app ships **no
  checklist content** - see "Scope and accuracy".
* **Template versions.** Saving a change bumps the version. A filed inspection carries a
  **complete snapshot** of the template as it stood when the run started, so a report
  printed years later shows the checklist that was actually walked, not today's.
* **An inspection run** against one site, unit or machine: every item is `pass`, `fail`,
  `not applicable` or **not answered**, with a remark, and photographs attached to the
  item they are evidence for.
* **Counts that cannot be rounded into a verdict.** Every stamp the app prints carries its
  counts: `INCOMPLETE - 24 of 28 items answered: 14 pass, 5 fail, 5 not applicable,
  4 NOT ANSWERED`. The report also names the items nobody answered.
* **A signature captured on the device**, with the signer's typed name, their typed role
  and the device clock time - and a plain sentence about what that evidences.
* **An append-only register with a sha256 hash chain**, a verify operation that names the
  entry where the chain breaks, and corrections that supersede rather than overwrite.
* **A print-ready A4 report**: one self-contained HTML page, photographs and signature
  inside it, that you open and print (choose "Save as PDF"). No PDF library.

## Who it's for

Small safety, commissioning and periodic-inspection firms, and the technicians who walk
the checklist: lift and genset commissioning, electrical panels, fire equipment, plant
handover, periodic equipment checks. One tablet or phone per technician, often in a
basement or plant room with no signal.

Defect snagging and handover sign-off - raising defects against a contractor, chasing them
to closure and signing off at handover - are a different job and a different Open MSME
tool: [snagpin](https://sreenivas-sadhu-prabhakara.github.io/snagpin-punch-list-handover-sign-off/).
This tool owns inspection templates and inspection runs.

## The rules it implements

**This app cites no statute, standard or scheme, because none applies to it.** What gets
inspected, and which standard that comes from, is the operator's own document; the app
never supplies, checks or validates checklist content. The rules below are the app's own,
and each one is enforced in code and held by a test.

| Rule | Where it is enforced | Test |
| --- | --- | --- |
| An unanswered item is never a pass. "Answered" is counted apart from pass / fail / NA, and every headline states how many items were answered | `lib/domain/summary.dart`, `lib/domain/report_document.dart` | `test/summary_test.dart`, `test/report_document_test.dart` |
| A "not applicable" must carry a reason; the register refuses one without, naming the items | `lib/data/register_store.dart` | `test/store_test.dart` |
| A failed item must carry a remark saying what was wrong | `lib/data/register_store.dart` | `test/store_test.dart` |
| A filed inspection is never edited or deleted; a correction is a new entry naming the one it supersedes, and both stay | `lib/domain/register.dart`, `lib/data/register_store.dart` | `test/store_test.dart`, `test/app_smoke_test.dart` |
| The recording time comes from the device clock inside the save path and cannot be supplied by a caller; the asserted inspection date is a separate field, and a future date is refused | `lib/data/register_store.dart` (`InspectionDraft` has no recording-time field) | `test/store_test.dart` |
| A filed inspection renders against the template version it was run on; editing a template changes nothing already filed | `lib/domain/template.dart`, `lib/domain/inspection.dart` | `test/store_test.dart` |
| sha256 chain over a **version-tagged** canonical form (`inspection-entry-v1`), covering the checklist wording, every answer, photograph digests and signature strokes; verify names the entry that breaks | `lib/domain/register.dart` | `test/chain_test.dart` (mutates a **stored** entry) |
| An entry written under a canonical form this build does not know is reported as *unverifiable*, never as intact | `lib/domain/register.dart` | `test/chain_test.dart` |
| A signature is never described as verified, certified or legally binding | `signatureCaveat` in `lib/domain/inspection.dart`, used by the screens and the report | `test/report_document_test.dart`, `test/app_smoke_test.dart` |
| A failure is never silent: a camera that refuses, a register that will not parse, a device that will not store, all surface in the UI | `lib/data/*`, `lib/ui/*` | `test/store_test.dart`, `test/app_smoke_test.dart` |
| No network calls, and no font or rendering engine fetched from a CDN | `pubspec.yaml`, `web/flutter_bootstrap.js`, ASCII allow-list over `lib/` | `test/domain_purity_test.dart` + the browser check below |

## Install and run

Flutter 3.44 or newer with Dart 3.12. The repository builds for the web as it stands;
`flutter create --platforms=android,ios .` adds the phone targets.

```sh
git clone https://github.com/sreenivas-sadhu-prabhakara/inspection-checklist-app.git
cd inspection-checklist-app

flutter pub get
flutter run -d chrome          # or a connected phone

flutter test                   # the counts, the chain, the report, the screens
flutter analyze

flutter build web --release
```

The app asks for the camera the first time you attach a photograph. Refuse, and the app
keeps working - photographs are optional, and a camera that refuses is reported as a
photograph that was *not* attached, never as an item that needed none.

### Printing a report

Open a filed inspection, choose **Report for the client (print to PDF)**, and the app hands
your own apps a single `.html` file (on a desktop browser with no share sheet it goes to
the clipboard instead, and says so). Open that file and press Print, then choose Save as
PDF. There is no PDF library in this app, by design.

## No network calls, and how that was verified

A Flutter web app fetches fonts and its rendering engine from Google by default. All three
holes are closed here, and all three are checked:

1. **Fonts.** The SDK's Roboto is bundled in `fonts/` and registered in `pubspec.yaml`
   under the family name **`Roboto`** - the name the web engine resolves its default text
   style by. Bundling it under any other name still leaves the engine fetching
   `fonts.gstatic.com`.
2. **Strings.** Every character in `lib/` is held to printable ASCII by a test with a
   pinned allow-list. An em dash, a middle dot or a curly apostrophe each make the engine
   download a Noto fallback font **per character**, even when the bundled font contains
   the glyph.
3. **The engine.** `web/flutter_bootstrap.js` sets `canvasKitBaseUrl: 'canvaskit/'`, so
   the engine is served from the app's own files instead of `www.gstatic.com`. No built
   web output is committed to this repository.
4. **Verified in a real browser.** `flutter build web --release` was served on
   `127.0.0.1`, driven end to end in headless Chromium (write a checklist, run it, be
   refused for an unexplained NA, fix it, file it), and **every request the page made was
   to its own origin**: 10 requests, 0 external, 0 console errors, 0 page errors.

The printed report fetches nothing either: no stylesheet, no font, no script, photographs
embedded as `data:` URIs and the signature as inline SVG.

## The print layout, checked in print

The report was rendered in headless Chromium with **print media emulation** at the A4
content box (182 x 269 mm at 96 dpi) and measured:

* no checklist row, photograph, finding, banner, footer or signature block is taller than
  one page, so none of them can be forced to split across a page break (every one also
  carries `break-inside: avoid`), and table headers repeat on each page;
* no element is wider than the 182 mm column, and no photograph overflows its figure; a
  photograph is also capped at 85 mm tall, because a full-page portrait photograph is what
  used to push a figure past the page box;
* the signature block carries the stamp and the counts **inside the same unbreakable box**,
  so a signature page separated from the rest still says what was signed;
* the sample report printed to 9 A4 pages with no external request.

## What the signature is

A signature captured on a tablet evidences that **somebody drew it on this device at the
time shown**. It does **not** verify who they are: the name and role beside it were typed
in, and nothing in this app checks them against an identity document, a licence register or
an employer. It is **not** a digital signature, it is **not** certified, and nothing here
makes it legally binding. The app says this on the signing screen before anybody signs, on
the filed inspection, and on the printed report under the signature.

## Where the data is, and who can read it

One JSON document in the device's own app storage, under the key
`inspection_checklist.register.v1`: the firm name, the checklist templates, every filed
inspection, every photograph, every signature, and any run in progress.

* **Android** - the app's private `shared_prefs` XML, under the app's own user id in
  `/data/data/dev.openmsme.inspection_checklist/`.
* **iOS** - `NSUserDefaults` inside the app's own container.
* **Web** - `localStorage` for the origin the app is served from, inside the browser
  profile of whoever is signed in to that computer.

**Who can read it:** anyone who can unlock the device and open the app; anyone holding a
full backup of the device; on the web, anyone using that browser profile. Nobody else -
there is no server, no account, no sync, and nothing is ever sent anywhere. Photographs of
a site, a machine or the people on it are personal data: treat the device as you would the
paper file. No site, client or person is put in a filename or a log - a printed report is
named after the first characters of its own hash, and the ids in the register carry no
names.

Because the register lives on one device and nowhere else there is **no automatic backup**,
and two people cannot keep one register between them.

## Scope and accuracy - what it does NOT do

* **It ships no checklist content.** Not one item, not one "standard" safety list. What
  gets inspected comes from your own procedure, the equipment manual, the client
  specification or the standard you work to. An authoritative-looking list invented by a
  program would be trusted and would be wrong.
* **It is not a certificate, an approval or a test report**, and it does not determine that
  anything is safe or fit for use. It records what the inspector says they found.
* **It does not make anyone compliant** with any regulation, standard or contract, and it
  cites none.
* **The signature is not an identity check.** See above.
* **The hash chain cannot detect entries deleted from the end** of the register - that is
  what the head hash and entry count printed on every report are for, so send them to your
  client and keep what you sent. It proves nothing about who wrote an entry, and nothing
  about whether what an entry says is true. An intact chain over an inspection that lies is
  an intact chain over a lie.
* **The recording time is only as good as the device clock.** There is no time server,
  because there are no network calls.
* **There is no sync, no merge and no backup.** One register, one device.
* **An inspection can be filed incomplete** - real inspections get interrupted - but it can
  never look complete. It is stamped INCOMPLETE and the unanswered items are named.

## Licence

MIT - see [LICENSE](LICENSE).
