import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inspection_checklist/domain/template.dart';

import 'support.dart';

/// Templates are read back from a stored document that may be years old, so
/// the parser has to be strict about what it will accept as a checklist.
void main() {
  group('a template round-trips through storage', () {
    test('every field, every item, in order', () {
      final original = testTemplate();
      final copy = ChecklistTemplate.fromJson(
        jsonDecode(jsonEncode(original.toJson())),
      )!;

      expect(copy.id, original.id);
      expect(copy.title, original.title);
      expect(copy.version, original.version);
      expect(copy.reference, original.reference);
      // Stored as UTC, so compare the instant, not its zone.
      expect(copy.revisedAt!.isAtSameMomentAs(original.revisedAt!), isTrue);
      expect(copy.itemCount, 4);
      expect(copy.walk.map((pair) => pair.$2.id), <String>[
        'it-1',
        'it-2',
        'it-3',
        'it-4',
      ]);
      expect(copy.walk.first.$1.title, 'Before energising');
      expect(copy.versionedTitle, 'Panel handover check v1');
    });

    test('an item can be found, and its section named', () {
      final template = testTemplate();
      expect(template.itemById('it-3')!.ref, '2.1');
      expect(template.sectionOfItem('it-3')!.title, 'After energising');
      expect(template.itemById('nope'), isNull);
      expect(template.sectionOfItem('nope'), isNull);
      expect(
        template.itemById('it-1')!.label,
        '1.1  Earth continuity measured at the enclosure',
      );
    });
  });

  group('what the parser refuses', () {
    test('a template with no id, no title or no version', () {
      expect(ChecklistTemplate.fromJson(<String, dynamic>{}), isNull);
      expect(
        ChecklistTemplate.fromJson(<String, dynamic>{'id': 't', 'title': ' '}),
        isNull,
      );
      expect(
        ChecklistTemplate.fromJson(<String, dynamic>{
          'id': 't',
          'title': 'x',
          'version': 0,
        }),
        isNull,
      );
      expect(ChecklistTemplate.fromJson('not a map'), isNull);
    });

    test('an item with no text is dropped, not kept as a blank question', () {
      final template = ChecklistTemplate.fromJson(<String, dynamic>{
        'id': 't',
        'title': 'x',
        'version': 1,
        'sections': <dynamic>[
          <String, dynamic>{
            'id': 's',
            'title': 'only section',
            'items': <dynamic>[
              <String, dynamic>{'id': 'a', 'text': 'real item'},
              <String, dynamic>{'id': 'b', 'text': '   '},
              <String, dynamic>{'text': 'no id'},
            ],
          },
        ],
      })!;

      expect(template.itemCount, 1);
      expect(template.itemById('a')!.text, 'real item');
    });

    test('duplicate ids are not loaded twice', () {
      final template = ChecklistTemplate.fromJson(<String, dynamic>{
        'id': 't',
        'title': 'x',
        'version': 1,
        'sections': <dynamic>[
          <String, dynamic>{
            'id': 's',
            'title': 'section',
            'items': <dynamic>[
              <String, dynamic>{'id': 'a', 'text': 'first'},
              <String, dynamic>{'id': 'a', 'text': 'second'},
            ],
          },
          <String, dynamic>{'id': 's', 'title': 'same id again'},
        ],
      })!;

      expect(template.sections.length, 1);
      expect(template.itemCount, 1);
      expect(template.itemById('a')!.text, 'first');
    });
  });
}
