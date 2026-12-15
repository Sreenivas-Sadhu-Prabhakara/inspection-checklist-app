/// Checklist templates: what gets inspected, and in what order.
///
/// A template is the operator's own document. This app ships **no checklist
/// content at all** - not one item, not one "standard" safety list. The items
/// in a safety or commissioning inspection come from the client's scope, the
/// equipment manual or a standard the firm is working to, and a plausible
/// looking list invented by a program is worse than an empty one, because a
/// technician will trust it and stop checking what is actually required.
///
/// ## Versions, and why an inspection carries a whole copy
///
/// Templates change: an item is reworded, a section is added, a check is
/// dropped. A report that re-rendered a two-year-old inspection against
/// today's template would misrepresent what was actually inspected - it would
/// show items that did not exist on the day and hide items that did.
///
/// So each template carries a [version], bumped on every saved edit, and a
/// filed inspection stores a **complete snapshot** of the template as it stood
/// when the run started. Nothing in the app renders a filed inspection against
/// the live template. Editing a template cannot change one word of anything
/// already filed, because the filed entry does not point at the template - it
/// contains it.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// One line of a checklist: the thing the technician is asked to look at.
class TemplateItem {
  const TemplateItem({
    required this.id,
    required this.text,
    this.ref = '',
    this.guidance = '',
  });

  final String id;

  /// What to check, in the operator's own words.
  final String text;

  /// The reference the operator's own document uses: `4.2`, `C-17`, `Q3(b)`.
  final String ref;

  /// Anything the inspector needs in front of them while answering: the method,
  /// the acceptance criterion, the instrument to use. The operator writes it;
  /// this app never fills it in.
  final String guidance;

  String get label => ref.isEmpty ? text : '$ref  $text';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'text': text,
    'ref': ref,
    'guidance': guidance,
  };

  static TemplateItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final text = raw['text'];
    if (id is! String || id.isEmpty) return null;
    if (text is! String || text.trim().isEmpty) return null;
    return TemplateItem(
      id: id,
      text: text,
      ref: raw['ref'] is String ? raw['ref'] as String : '',
      guidance: raw['guidance'] is String ? raw['guidance'] as String : '',
    );
  }
}

/// A group of items, in the order the technician walks them.
class TemplateSection {
  const TemplateSection({
    required this.id,
    required this.title,
    this.items = const <TemplateItem>[],
  });

  final String id;
  final String title;
  final List<TemplateItem> items;

  TemplateSection copyWith({String? title, List<TemplateItem>? items}) =>
      TemplateSection(
        id: id,
        title: title ?? this.title,
        items: items ?? this.items,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'items': items.map((i) => i.toJson()).toList(),
  };

  static TemplateSection? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    if (id is! String || id.isEmpty) return null;
    if (title is! String || title.trim().isEmpty) return null;
    final items = <TemplateItem>[];
    final rawItems = raw['items'];
    if (rawItems is List) {
      for (final item in rawItems) {
        final parsed = TemplateItem.fromJson(item);
        if (parsed != null && items.every((i) => i.id != parsed.id)) {
          items.add(parsed);
        }
      }
    }
    return TemplateSection(id: id, title: title, items: items);
  }
}

/// One checklist, at one version.
class ChecklistTemplate {
  const ChecklistTemplate({
    required this.id,
    required this.title,
    required this.version,
    this.reference = '',
    this.revisedAt,
    this.sections = const <TemplateSection>[],
  });

  final String id;
  final String title;

  /// 1 for a new template, +1 on every saved edit. A filed inspection names
  /// the version it was run on and carries its own copy of it.
  final int version;

  /// The operator's own document reference for this checklist: a procedure
  /// number, a standard, a client specification. Free text, never checked
  /// against anything by this app.
  final String reference;

  /// When this version was saved, from the device clock. Null for a template
  /// read back from an older document that did not record it.
  final DateTime? revisedAt;

  final List<TemplateSection> sections;

  /// Every item in walking order, with the section it belongs to.
  List<(TemplateSection, TemplateItem)> get walk =>
      <(TemplateSection, TemplateItem)>[
        for (final section in sections)
          for (final item in section.items) (section, item),
      ];

  List<TemplateItem> get allItems => <TemplateItem>[
    for (final section in sections) ...section.items,
  ];

  int get itemCount => allItems.length;

  TemplateItem? itemById(String itemId) {
    for (final item in allItems) {
      if (item.id == itemId) return item;
    }
    return null;
  }

  /// The section an item sits in, for printing it under the right heading.
  TemplateSection? sectionOfItem(String itemId) {
    for (final section in sections) {
      if (section.items.any((i) => i.id == itemId)) return section;
    }
    return null;
  }

  /// `Lift commissioning v3`. Used wherever a version has to travel with a
  /// title, which is everywhere a template is named.
  String get versionedTitle => '$title v$version';

  ChecklistTemplate copyWith({
    String? title,
    int? version,
    String? reference,
    DateTime? revisedAt,
    List<TemplateSection>? sections,
  }) => ChecklistTemplate(
    id: id,
    title: title ?? this.title,
    version: version ?? this.version,
    reference: reference ?? this.reference,
    revisedAt: revisedAt ?? this.revisedAt,
    sections: sections ?? this.sections,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'version': version,
    'reference': reference,
    'revisedAt': revisedAt?.toUtc().toIso8601String(),
    'sections': sections.map((s) => s.toJson()).toList(),
  };

  static ChecklistTemplate? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    final version = raw['version'];
    if (id is! String || id.isEmpty) return null;
    if (title is! String || title.trim().isEmpty) return null;
    if (version is! int || version < 1) return null;
    final sections = <TemplateSection>[];
    final rawSections = raw['sections'];
    if (rawSections is List) {
      for (final section in rawSections) {
        final parsed = TemplateSection.fromJson(section);
        if (parsed != null && sections.every((s) => s.id != parsed.id)) {
          sections.add(parsed);
        }
      }
    }
    return ChecklistTemplate(
      id: id,
      title: title,
      version: version,
      reference: raw['reference'] is String ? raw['reference'] as String : '',
      revisedAt: DateTime.tryParse(
        raw['revisedAt'] is String ? raw['revisedAt'] as String : '',
      ),
      sections: sections,
    );
  }
}
