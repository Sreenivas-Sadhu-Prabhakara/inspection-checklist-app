import 'package:flutter/material.dart';

import '../domain/register.dart';
import 'app_scope.dart';
import 'widgets.dart';

/// The firm's name, the chain, and what is actually stored on this device.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _organisation = TextEditingController();
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _organisation.text = RegisterScope.read(context).register.organisationName;
  }

  @override
  void dispose() {
    _organisation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = RegisterScope.of(context);
    final register = store.register;
    final chain = store.verify();
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: <Widget>[
            TextField(
              controller: _organisation,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Inspection firm name (printed on reports)',
              ),
              onEditingComplete: () =>
                  store.setOrganisationName(_organisation.text),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => store.setOrganisationName(_organisation.text),
              icon: const Icon(Icons.save_outlined),
              label: const Text('Save the firm name'),
            ),
            ScreenSection(
              title: 'The register and its chain',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (chain.needsAttention)
                    AlertBox(
                      title: 'The register does not check out',
                      text: chain.headline,
                    )
                  else
                    Text(chain.headline, style: const TextStyle(height: 1.35)),
                  const SizedBox(height: 10),
                  SelectableText(
                    'Head sha256: ${chain.headHash}\n'
                    'Entries: ${chain.entryCount}',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Send the head hash and the entry count to your client '
                    'from time to time, and keep what you sent. The chain '
                    'shows that no entry has been altered or reordered, but '
                    'deleting entries from the END of the register still '
                    'verifies: only somebody holding an older head hash and '
                    'count can see that. The chain says nothing about who '
                    'wrote an entry, and nothing about whether what it says '
                    'is true.',
                    style: TextStyle(
                      height: 1.35,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => showNotice(
                      context,
                      title: 'Chain re-walked',
                      message:
                          '${chain.headline}\n\nHead sha256: '
                          '${chain.headHash}\nEntries: ${chain.entryCount}',
                    ),
                    icon: const Icon(Icons.verified_outlined),
                    label: const Text('Verify the chain now'),
                  ),
                ],
              ),
            ),
            ScreenSection(
              title: 'What is stored, and who can read it',
              child: Text(
                'Everything is in one document on this device: the '
                'checklists, every filed inspection, every photograph and '
                'every signature. There is no server, no account and no sync, '
                'and the app makes no network calls at all.\n\n'
                'Anyone who can unlock this device and open this app can read '
                'all of it, and so can anyone with a backup of the device or '
                '- in a browser - the browser profile. Photographs of a site, '
                'a machine or the people on it are personal data: treat the '
                'device as you would the paper file.\n\n'
                '${register.inspections.length} inspection(s) and '
                '${register.templates.length} checklist(s) are stored here.',
                style: TextStyle(height: 1.4, color: scheme.onSurfaceVariant),
              ),
            ),
            ScreenSection(
              title: 'What this app is not for',
              child: Text(
                'Defect snagging and handover sign-off are a different job '
                'and a different Open MSME tool (snagpin). This one is for '
                'inspection checklists and inspection runs: the template you '
                'walk, the answers, the evidence and the report.\n\n'
                'This app does not make anybody compliant, certified or '
                'eligible for anything, and it does not know what your '
                'checklist should contain.',
                style: TextStyle(height: 1.4, color: scheme.onSurfaceVariant),
              ),
            ),
            ScreenSection(
              title: 'Delete everything on this device',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'There is no copy anywhere else. Print the reports you '
                    'need before doing this.',
                    style: TextStyle(
                      height: 1.35,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => _deleteEverything(context),
                    icon: const Icon(Icons.delete_forever_outlined),
                    label: const Text('Delete all data'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteEverything(BuildContext context) async {
    final store = RegisterScope.read(context);
    final count = store.register.inspections.length;
    final once = await confirm(
      context,
      title: 'Delete everything?',
      message:
          'This removes $count filed inspection(s), every checklist, every '
          'photograph and every signature from this device. It cannot be '
          'undone.',
      confirmLabel: 'Continue',
    );
    if (!once || !context.mounted) return;
    final twice = await confirm(
      context,
      title: 'Really delete everything?',
      message:
          'Last check. The register and its chain are gone for good once this '
          'finishes.',
      confirmLabel: 'Delete it all',
    );
    if (!twice || !context.mounted) return;
    await store.deleteEverything();
    if (!context.mounted) return;
    await showNotice(
      context,
      title: 'Deleted',
      message:
          'Everything on this device has been deleted. The register is empty '
          'and the chain starts again from $chainGenesis.',
    );
  }
}
