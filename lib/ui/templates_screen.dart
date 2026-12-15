import 'package:flutter/material.dart';

import '../data/register_store.dart';
import '../domain/dates.dart';
import '../domain/summary.dart';
import '../domain/template.dart';
import 'app_scope.dart';
import 'widgets.dart';

/// The checklists this device holds.
///
/// The app ships none. What gets inspected comes from the operator's own
/// procedure, the equipment manual or the client specification, and a list
/// invented by a program would be trusted and would be wrong.
class TemplatesScreen extends StatelessWidget {
  const TemplatesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Checklists')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: <Widget>[
            Text(
              'This app ships no checklist content. The items come from your '
              'own procedure, the equipment manual or the client '
              'specification - write them here once and walk them every time.',
              style: TextStyle(color: scheme.onSurfaceVariant, height: 1.35),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const TemplateEditScreen(),
                ),
              ),
              icon: const Icon(Icons.add),
              label: const Text('New checklist'),
            ),
            const SizedBox(height: 16),
            if (register.templates.isEmpty)
              Text(
                'No checklists yet.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            for (final template in register.templates)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          TemplateEditScreen(templateId: template.id),
                    ),
                  ),
                  title: Text(
                    template.versionedTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const SizedBox(height: 4),
                      Text(
                        '${template.sections.length} section(s), '
                        '${template.itemCount} item(s)'
                        '${template.reference.isEmpty ? '' : '\nref ${template.reference}'}',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          height: 1.3,
                        ),
                      ),
                      Text(
                        '${register.filedCountForTemplate(template.id)} filed '
                        'inspection(s) were run on this checklist and keep the '
                        'version they were run on'
                        '${template.revisedAt == null ? '' : '\nthis version saved ${stampLabel(template.revisedAt!)}'}',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Writes or edits one checklist.
///
/// Saving a change bumps the version. Inspections already filed are not
/// touched: each carries its own complete copy of the checklist it was run on,
/// which is the only way an old report can still be true.
class TemplateEditScreen extends StatefulWidget {
  const TemplateEditScreen({this.templateId, super.key});

  final String? templateId;

  @override
  State<TemplateEditScreen> createState() => _TemplateEditScreenState();
}

class _TemplateEditScreenState extends State<TemplateEditScreen> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _reference = TextEditingController();
  final List<TemplateSection> _sections = <TemplateSection>[];
  ChecklistTemplate? _existing;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final id = widget.templateId;
    if (id == null) return;
    final existing = RegisterScope.read(context).register.templateById(id);
    if (existing == null) return;
    _existing = existing;
    _title.text = existing.title;
    _reference.text = existing.reference;
    _sections.addAll(existing.sections);
  }

  @override
  void dispose() {
    _title.dispose();
    _reference.dispose();
    super.dispose();
  }

  RegisterStore get _store => RegisterScope.read(context);

  Future<void> _addSection() async {
    final title = await _promptText(
      context,
      title: 'New section',
      label: 'Section heading, e.g. "Mechanical" or "Before energising"',
    );
    if (title == null || title.trim().isEmpty) return;
    setState(() {
      _sections.add(
        TemplateSection(id: _store.newId('s'), title: title.trim()),
      );
    });
  }

  Future<void> _renameSection(int index) async {
    final title = await _promptText(
      context,
      title: 'Rename section',
      label: 'Section heading',
      initial: _sections[index].title,
    );
    if (title == null || title.trim().isEmpty) return;
    setState(() {
      _sections[index] = _sections[index].copyWith(title: title.trim());
    });
  }

  Future<void> _addItem(int sectionIndex) async {
    final item = await _promptItem(context, store: _store);
    if (item == null) return;
    setState(() {
      final section = _sections[sectionIndex];
      _sections[sectionIndex] = section.copyWith(
        items: <TemplateItem>[...section.items, item],
      );
    });
  }

  Future<void> _editItem(int sectionIndex, int itemIndex) async {
    final section = _sections[sectionIndex];
    final item = await _promptItem(
      context,
      store: _store,
      existing: section.items[itemIndex],
    );
    if (item == null) return;
    setState(() {
      final items = List<TemplateItem>.of(section.items);
      items[itemIndex] = item;
      _sections[sectionIndex] = section.copyWith(items: items);
    });
  }

  void _removeItem(int sectionIndex, int itemIndex) {
    setState(() {
      final section = _sections[sectionIndex];
      final items = List<TemplateItem>.of(section.items)..removeAt(itemIndex);
      _sections[sectionIndex] = section.copyWith(items: items);
    });
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      await showNotice(
        context,
        title: 'Name the checklist',
        message: 'A checklist needs a title before it can be saved.',
      );
      return;
    }
    final before = _existing;
    final saved = await _store.saveTemplate(
      id: widget.templateId,
      title: _title.text,
      reference: _reference.text,
      sections: List<TemplateSection>.unmodifiable(_sections),
    );
    if (!mounted) return;
    final filed = _store.register.filedCountForTemplate(saved.id);
    await showNotice(
      context,
      title: before == null
          ? 'Checklist saved'
          : (saved.version == before.version
                ? 'Nothing changed'
                : 'Saved as version ${saved.version}'),
      message: before == null
          ? '"${saved.title}" is version 1 and has ${saved.itemCount} item(s).'
          : (saved.version == before.version
                ? 'This checklist is unchanged, so it is still version '
                      '${saved.version}.'
                : 'This checklist is now version ${saved.version}. '
                      '$filed inspection(s) already filed against it keep the '
                      'version they were run on, and their reports still show '
                      'the items as they were on the day.'),
    );
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final existing = _existing;
    final filed = existing == null
        ? 0
        : _store.register.filedCountForTemplate(existing.id);

    return Scaffold(
      appBar: AppBar(
        title: Text(existing == null ? 'New checklist' : 'Edit checklist'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: <Widget>[
            if (existing != null && filed > 0) ...<Widget>[
              AlertBox(
                level: FindingLevel.notice,
                title:
                    'Version ${existing.version}, $filed inspection(s) '
                    'filed',
                text:
                    'Saving a change makes this version '
                    '${existing.version + 1}. The $filed inspection(s) already '
                    'filed are not touched: each one carries its own copy of '
                    'the checklist as it stood when it was run, and its report '
                    'still prints those items.',
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Checklist title, e.g. "Lift commissioning"',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reference,
              decoration: const InputDecoration(
                labelText: 'Your own document reference (optional)',
                helperText:
                    'A procedure number, a standard, a client specification. '
                    'Free text; this app does not check it against anything.',
                helperMaxLines: 3,
              ),
            ),
            const SizedBox(height: 20),
            for (var s = 0; s < _sections.length; s++)
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              _sections[s].title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Rename section',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _renameSection(s),
                          ),
                          IconButton(
                            tooltip: 'Remove section',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () =>
                                setState(() => _sections.removeAt(s)),
                          ),
                        ],
                      ),
                      if (_sections[s].items.isEmpty)
                        Text(
                          'No items in this section yet.',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      for (var i = 0; i < _sections[s].items.length; i++)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(_sections[s].items[i].text),
                          subtitle: Text(
                            <String>[
                              if (_sections[s].items[i].ref.isNotEmpty)
                                'ref ${_sections[s].items[i].ref}',
                              if (_sections[s].items[i].guidance.isNotEmpty)
                                _sections[s].items[i].guidance,
                            ].join(' - '),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                tooltip: 'Edit item',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () => _editItem(s, i),
                              ),
                              IconButton(
                                tooltip: 'Remove item',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => _removeItem(s, i),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => _addItem(s),
                        icon: const Icon(Icons.add),
                        label: const Text('Add item'),
                      ),
                    ],
                  ),
                ),
              ),
            OutlinedButton.icon(
              onPressed: _addSection,
              icon: const Icon(Icons.add),
              label: const Text('Add section'),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Save checklist'),
            ),
            if (existing != null) ...<Widget>[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final yes = await confirm(
                    context,
                    title: 'Retire this checklist?',
                    message:
                        'It stops being offered for new inspections. The '
                        '$filed inspection(s) already filed against it are not '
                        'touched and their reports still print in full.',
                    confirmLabel: 'Retire it',
                  );
                  if (!yes || !context.mounted) return;
                  await _store.removeTemplate(existing.id);
                  if (!context.mounted) return;
                  Navigator.of(context).pop();
                },
                icon: const Icon(Icons.archive_outlined),
                label: const Text('Retire this checklist'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<String?> _promptText(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: label),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(controller.text),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

Future<TemplateItem?> _promptItem(
  BuildContext context, {
  required RegisterStore store,
  TemplateItem? existing,
}) {
  final text = TextEditingController(text: existing?.text ?? '');
  final ref = TextEditingController(text: existing?.ref ?? '');
  final guidance = TextEditingController(text: existing?.guidance ?? '');
  return showDialog<TemplateItem>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(existing == null ? 'New item' : 'Edit item'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: text,
              autofocus: true,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'What is checked'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ref,
              decoration: const InputDecoration(
                labelText: 'Your reference (optional), e.g. 4.2',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: guidance,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Method or acceptance criterion (optional)',
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (text.text.trim().isEmpty) return;
            Navigator.of(dialogContext).pop(
              TemplateItem(
                id: existing?.id ?? store.newId('it'),
                text: text.text.trim(),
                ref: ref.text.trim(),
                guidance: guidance.text.trim(),
              ),
            );
          },
          child: const Text('OK'),
        ),
      ],
    ),
  );
}
