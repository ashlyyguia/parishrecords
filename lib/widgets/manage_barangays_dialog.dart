import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/household_provider.dart';

/// Admin editor for the barangay list used by household forms.
Future<void> showManageBarangaysDialog(BuildContext context) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => const _ManageBarangaysDialog(),
  );
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Barangay list saved.')));
  }
}

class _ManageBarangaysDialog extends ConsumerStatefulWidget {
  const _ManageBarangaysDialog();

  @override
  ConsumerState<_ManageBarangaysDialog> createState() =>
      _ManageBarangaysDialogState();
}

class _ManageBarangaysDialogState
    extends ConsumerState<_ManageBarangaysDialog> {
  final _addCtrl = TextEditingController();
  final _addFocus = FocusNode();
  List<String> _names = [];
  List<String> _original = [];
  bool _loading = true;
  bool _saving = false;
  bool _importing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _addCtrl.dispose();
    _addFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final names = await ref.read(barangayRepositoryProvider).getBarangays();
      if (!mounted) return;
      setState(() {
        _names = [...names];
        _original = [...names];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load the list: $e';
      });
    }
  }

  bool _has(String name) =>
      _names.any((n) => n.toLowerCase() == name.toLowerCase());

  void _sort() =>
      _names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  void _add() {
    final name = _addCtrl.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty) return;
    if (_has(name)) {
      setState(() => _error = '"$name" is already on the list.');
      return;
    }
    setState(() {
      _names.add(name);
      _sort();
      _error = null;
      _addCtrl.clear();
    });
    _addFocus.requestFocus();
  }

  Future<void> _rename(String oldName) async {
    final ctrl = TextEditingController(text: oldName);
    final next = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename barangay'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Barangay name'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    final name = (next ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty || name == oldName || !mounted) return;
    if (name.toLowerCase() != oldName.toLowerCase() && _has(name)) {
      setState(() => _error = '"$name" is already on the list.');
      return;
    }
    setState(() {
      _names[_names.indexOf(oldName)] = name;
      _sort();
      _error = null;
    });
  }

  /// Adds every barangay already used by a saved household.
  Future<void> _importFromHouseholds() async {
    setState(() => _importing = true);
    try {
      final used = await ref.read(householdRepositoryProvider).getBarangays();
      if (!mounted) return;
      var added = 0;
      setState(() {
        for (final n in used) {
          final name = n.trim();
          if (name.isNotEmpty && !_has(name)) {
            _names.add(name);
            added++;
          }
        }
        _sort();
        _importing = false;
        _error = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added == 0
                ? 'No new barangays found in households.'
                : 'Added $added barangay${added == 1 ? '' : 's'} from households.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _error = 'Could not read households: $e';
      });
    }
  }

  bool get _dirty =>
      _names.length != _original.length ||
      !_names.every((n) => _original.contains(n));

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(barangayRepositoryProvider).saveBarangays(_names);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.map_outlined),
          SizedBox(width: 10),
          Text('Barangays'),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'These are the choices for the Barangay field when '
                    'parishioners, staff, or admins add or edit a household.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _addCtrl,
                          focusNode: _addFocus,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'New barangay',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onSubmitted: (_) => _add(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _add,
                        icon: const Icon(Icons.add),
                        label: const Text('Add'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        '${_names.length} barangay${_names.length == 1 ? '' : 's'}',
                        style: theme.textTheme.labelLarge,
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _importing ? null : _importFromHouseholds,
                        icon: _importing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.download_outlined, size: 18),
                        label: const Text('Import from households'),
                      ),
                    ],
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        _error!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.error,
                        ),
                      ),
                    ),
                  Flexible(
                    child: Container(
                      constraints: const BoxConstraints(maxHeight: 340),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: cs.outlineVariant.withValues(alpha: 0.6),
                        ),
                      ),
                      child: _names.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                'No barangays yet. Until you add some, the '
                                'Barangay field stays a free-text box.',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: _names.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, i) {
                                final name = _names[i];
                                return ListTile(
                                  dense: true,
                                  title: Text(name),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Rename',
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 18,
                                        ),
                                        onPressed: () => _rename(name),
                                      ),
                                      IconButton(
                                        tooltip: 'Remove',
                                        icon: Icon(
                                          Icons.delete_outline,
                                          size: 18,
                                          color: cs.error,
                                        ),
                                        onPressed: () => setState(
                                          () => _names.removeAt(i),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Removing or renaming a barangay does not change '
                    'households that already use it.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: (_saving || _loading || !_dirty) ? null : _save,
          child: Text(_saving ? 'Saving...' : 'Save'),
        ),
      ],
    );
  }
}
