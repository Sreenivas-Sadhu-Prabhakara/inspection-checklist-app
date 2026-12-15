import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the promises a reader cannot check by reading one file: the domain
/// runs without a device, nothing reaches the network, and not one glyph is
/// fetched from outside.
void main() {
  Iterable<File> dartFiles(Directory dir) => dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));

  final domain = Directory('lib/domain');
  final lib = Directory('lib');

  test('the domain directory holds the rules', () {
    expect(domain.existsSync(), isTrue);
    expect(dartFiles(domain).length, greaterThanOrEqualTo(5));
  });

  test('no file in lib/domain imports Flutter or anything platform-bound', () {
    const banned = <String>[
      'package:flutter/',
      'package:flutter_test/',
      'dart:ui',
      'dart:io',
      'package:shared_preferences/',
      'package:image_picker/',
      'package:share_plus/',
    ];

    final offences = <String>[];
    for (final file in dartFiles(domain)) {
      for (final line in file.readAsStringSync().split('\n')) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('import ') && !trimmed.startsWith('export ')) {
          continue;
        }
        for (final needle in banned) {
          if (trimmed.contains(needle)) offences.add('${file.path}: $trimmed');
        }
      }
    }
    expect(offences, isEmpty);
  });

  test('no file anywhere in lib makes a network call', () {
    // There is no backend, no account and no sync. Everything stays in one
    // document on the device.
    const banned = <String>[
      'package:http/',
      'dart:html',
      'package:web/',
      'HttpClient',
      'Socket.connect',
      'WebSocket',
      'googleapis',
      'fonts.googleapis',
      'gstatic',
      'firebase',
    ];

    final offences = <String>[];
    for (final file in dartFiles(lib)) {
      final source = file.readAsStringSync();
      for (final needle in banned) {
        if (source.contains(needle)) offences.add('${file.path}: $needle');
      }
    }
    expect(offences, isEmpty);
  });

  group('the app fetches no font, which means its strings stay in ASCII', () {
    /// The pinned allow-list. Printable ASCII, plus the two whitespace
    /// characters source code needs.
    ///
    /// This is not pedantry about style. Flutter's web engine resolves a
    /// glyph it cannot find in the bundled family by downloading a Noto
    /// fallback **per character** from fonts.gstatic.com - an em dash, a
    /// middle dot or a curly apostrophe each cost one network request from an
    /// app that promises to make none, and it happens even when the bundled
    /// font does contain the character. Writing "-", "." and "'" costs
    /// nothing and keeps the promise.
    bool isAllowed(int codeUnit) =>
        (codeUnit >= 0x20 && codeUnit <= 0x7E) ||
        codeUnit == 0x0A ||
        codeUnit == 0x09;

    test('every character in lib/ is in the allow-list', () {
      final offences = <String>[];
      for (final file in dartFiles(lib)) {
        final lines = file.readAsStringSync().split('\n');
        for (var i = 0; i < lines.length; i++) {
          for (final unit in lines[i].codeUnits) {
            if (isAllowed(unit)) continue;
            offences.add(
              '${file.path}:${i + 1} holds U+'
              '${unit.toRadixString(16).toUpperCase().padLeft(4, '0')}',
            );
          }
        }
      }
      expect(
        offences,
        isEmpty,
        reason:
            'Each of these characters makes the web engine fetch a Noto '
            'fallback font for that one glyph. Use the ASCII equivalent: '
            '- for an em or en dash, . for a middle dot, \' for a curly '
            'apostrophe, "..." for an ellipsis.',
      );
    });

    test('the characters that have bitten other builds are not present', () {
      // Named explicitly, because a future edit will be tempted by them.
      const tempting = <String, String>{
        '—': 'em dash',
        '–': 'en dash',
        '·': 'middle dot',
        '’': 'curly apostrophe',
        '“': 'left curly quote',
        '”': 'right curly quote',
        '…': 'ellipsis',
        ' ': 'non-breaking space',
      };
      final offences = <String>[];
      for (final file in dartFiles(lib)) {
        final source = file.readAsStringSync();
        tempting.forEach((character, name) {
          if (source.contains(character)) offences.add('${file.path}: $name');
        });
      }
      expect(offences, isEmpty);
    });

    test('the SDK Roboto is bundled under the family name Roboto', () {
      // Bundling it under any other name leaves the engine's default text
      // style resolving "Roboto" and going to the network for it.
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('- family: Roboto'));
      expect(pubspec, contains('fonts/Roboto-Regular.ttf'));
      expect(File('fonts/Roboto-Regular.ttf').existsSync(), isTrue);
      expect(File('fonts/Roboto_LICENSE.txt').existsSync(), isTrue);
      expect(
        File('lib/ui/theme.dart').readAsStringSync(),
        contains("fontFamily: 'Roboto'"),
      );
    });

    test('the web engine is told to load CanvasKit from this app', () {
      // `flutter build web` points canvasKitBaseUrl at www.gstatic.com by
      // default, which would be several megabytes fetched from a third party
      // by an app that promises no network calls.
      final bootstrap = File('web/flutter_bootstrap.js').readAsStringSync();
      expect(bootstrap, contains("canvasKitBaseUrl: 'canvaskit/'"));
    });
  });
}
