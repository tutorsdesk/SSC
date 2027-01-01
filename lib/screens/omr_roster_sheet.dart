import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../services/omr/omr_roster.dart';
import '../services/omr/omr_store.dart';
import '../theme/app_theme.dart';
import '../theme/design_tokens.dart';
import '../widgets/app_icon.dart';
import '../widgets/td_ui.dart';

/// Opens the class-roster editor for [batchName] (empty to start a new one)
/// and returns the saved roster, or null when the teacher backed out.
///
/// A roster is a batch's roll → name list: paste it once from the class
/// register, reuse it for every exam that batch sits.
Future<OmRoster?> showOmRosterEditor(
  BuildContext context, {
  String batchName = '',
}) =>
    showModalBottomSheet<OmRoster>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      showDragHandle: true,
      // The paste box sits low in the sheet, so the keyboard must shorten the
      // visible area instead of covering it (isScrollControlled + viewInsets).
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: 0.94,
          child: OmRosterEditor(initialBatch: batchName),
        ),
      ),
    );

/// The editor body. Public so a screen can host it inline if it ever needs
/// to; [showOmRosterEditor] is the usual way in.
class OmRosterEditor extends StatefulWidget {
  final String initialBatch;

  const OmRosterEditor({super.key, this.initialBatch = ''});

  @override
  State<OmRosterEditor> createState() => _OmRosterEditorState();
}

class _OmRosterEditorState extends State<OmRosterEditor> {
  late final TextEditingController _batch =
      TextEditingController(text: widget.initialBatch);
  final TextEditingController _paste = TextEditingController();
  final TextEditingController _roll = TextEditingController();
  final TextEditingController _name = TextEditingController();

  List<OmRosterEntry> _entries = [];
  String? _status;
  bool _loaded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _batch.dispose();
    _paste.dispose();
    _roll.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final batch = widget.initialBatch.trim();
    final name =
        batch.isNotEmpty ? batch : (await OmrStore.loadLastRosterName()) ?? '';
    final json = name.isEmpty ? null : await OmrStore.loadRoster(name);
    if (!mounted) return;
    setState(() {
      _loaded = true;
      if (name.isNotEmpty) _batch.text = name;
      if (json != null) {
        final roster = OmRoster.fromJson(json);
        _entries = List<OmRosterEntry>.of(roster.entries);
        _status = 'Loaded ${roster.batchName} · ${roster.length} students';
      }
    });
  }

  /// Adds [incoming] to the list without disturbing rows already there: a
  /// roll that is already on the roster keeps its name, and a roll that was
  /// only there as a number picks the pasted name up.
  int _merge(List<OmRosterEntry> incoming) {
    final next = List<OmRosterEntry>.of(_entries);
    var added = 0;
    for (final entry in incoming) {
      final at = next.indexWhere((e) => e.key == entry.key);
      if (at < 0) {
        next.add(entry);
        added++;
      } else if (next[at].name.trim().isEmpty && entry.name.trim().isNotEmpty) {
        next[at] = entry;
      }
    }
    setState(() => _entries = next);
    return added;
  }

  void _applyPaste() {
    final text = _paste.text;
    if (text.trim().isEmpty) {
      setState(() => _status = 'Nothing to add — paste the list first.');
      return;
    }
    final parsed = parseOmRoster(text);
    if (parsed.isEmpty) {
      setState(() => _status = 'No rolls found in that text.');
      return;
    }
    final added = _merge(parsed.entries);
    _paste.clear();
    FocusScope.of(context).unfocus();
    setState(() {
      _status = added == parsed.entries.length
          ? 'Added ${parsed.note}'
          : 'Added $added · ${parsed.note}';
    });
  }

  /// A CSV from the class register straight into the roster — the same
  /// parser, so a `Roll,Name` export, a tab-separated export and a list
  /// copied out of a spreadsheet all work.
  Future<void> _importCsv() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Import class list',
        type: FileType.custom,
        allowedExtensions: const ['csv', 'txt', 'tsv'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final picked = result.files.single;
      final bytes = picked.bytes ??
          (picked.path == null ? null : await File(picked.path!).readAsBytes());
      if (bytes == null) {
        if (mounted) setState(() => _status = 'That file could not be read.');
        return;
      }
      final text = utf8.decode(bytes, allowMalformed: true);
      final parsed = parseOmRoster(text);
      if (!mounted) return;
      if (parsed.isEmpty) {
        setState(() => _status = '${picked.name}: no rolls found.');
        return;
      }
      final added = _merge(parsed.entries);
      setState(() {
        _status = '${picked.name}: added $added of ${parsed.entries.length}';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'Import failed: $error');
    }
  }

  Future<void> _editEntry(OmRosterEntry? entry) async {
    _roll.text = entry?.roll ?? '';
    _name.text = entry?.name ?? '';
    final saved = await showDialog<OmRosterEntry>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(entry == null ? 'Add student' : 'Edit student'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _roll,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Roll'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final roll = _roll.text.trim();
              final name = _name.text.trim();
              if (roll.isEmpty && name.isEmpty) {
                Navigator.of(c).pop();
                return;
              }
              Navigator.of(c).pop(OmRosterEntry(roll: roll, name: name));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == null || !mounted) return;
    final at = _entries.indexWhere((e) => e.key == saved.key);
    setState(() {
      final next = List<OmRosterEntry>.of(_entries);
      if (at < 0) {
        next.add(saved);
      } else {
        next[at] = saved;
      }
      _entries = next;
      _status = null;
    });
  }

  void _remove(OmRosterEntry entry) {
    setState(() {
      _entries = [
        for (final e in _entries)
          if (e.key != entry.key) e,
      ];
    });
  }

  Future<void> _save() async {
    final batch = _batch.text.trim();
    if (batch.isEmpty) {
      setState(() => _status = 'Give the batch a name — "HSC 27" is enough.');
      return;
    }
    if (_entries.isEmpty) {
      setState(() => _status = 'Add at least one student.');
      return;
    }
    setState(() => _saving = true);
    final roster = OmRoster(batchName: batch, entries: _entries);
    await OmrStore.saveRoster(batch, roster.toJson());
    if (!mounted) return;
    Navigator.of(context).pop(roster);
  }

  Future<void> _deleteRoster() async {
    final batch = _batch.text.trim();
    if (batch.isEmpty) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this roster?'),
        content: Text(
          'The $batch roll list is removed from this device. Scanned '
          'sheets and their results are not touched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    await OmrStore.deleteRoster(batch);
    if (!mounted) return;
    setState(() {
      _entries = [];
      _status = 'Roster deleted.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 6),
            child: Row(
              children: [
                const AppDuotoneIcon(
                  PhosphorIcons.usersThreeDuotone,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Class roster',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                TdIconButton(
                  icon: PhosphorIconsRegular.fileText,
                  tooltip: 'Import a CSV roster (roll, name)',
                  onTap: _importCsv,
                ),
                const SizedBox(width: 4),
                TdIconButton(
                  icon: PhosphorIconsRegular.x,
                  tooltip: 'Close',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          Expanded(
            child: !_loaded
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      TextField(
                        controller: _batch,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Batch / class name',
                          hintText: 'HSC 27 · Physics',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Saved by this name, so the same list comes back for '
                        'every exam the batch sits.',
                        style: TextStyle(fontSize: 11, color: AppTheme.muted),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'Paste a list',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Roll, Name · Roll - Name · tab separated · plain '
                        '"12 Nusrat Jahan". Headers and blank lines are '
                        'ignored, Bengali digits welcome.',
                        style: TextStyle(fontSize: 11, color: AppTheme.muted),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _paste,
                        minLines: 3,
                        maxLines: 6,
                        style: const TextStyle(fontSize: 13),
                        // Selection and paste handles need air above the
                        // instructions, and the field itself must clear the
                        // keyboard when it takes focus.
                        scrollPadding: const EdgeInsets.only(bottom: 140),
                        decoration: const InputDecoration(
                          hintText: '০৪৫২১, নুসরাত জাহান\n4522 - Md. Rahman',
                          border: OutlineInputBorder(),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          FilledButton.icon(
                            onPressed: _applyPaste,
                            icon: const AppIcon(
                              PhosphorIcons.plus,
                              size: 16,
                              color: AppColors.onColor,
                            ),
                            label: const Text('Add rows'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: _importCsv,
                            icon: const AppIcon(
                              PhosphorIcons.downloadSimple,
                              size: 16,
                            ),
                            label: const Text('CSV'),
                          ),
                        ],
                      ),
                      if (_status != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _status!,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.muted,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Text(
                            'Students (${_entries.length})',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () => _editEntry(null),
                            icon: const AppIcon(
                              PhosphorIcons.plusCircle,
                              size: 16,
                            ),
                            label: const Text('Add one'),
                          ),
                        ],
                      ),
                      if (_entries.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          child: Center(
                            child: Text(
                              'No students yet.',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.muted,
                              ),
                            ),
                          ),
                        ),
                      for (final entry in _entries)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          onTap: () => _editEntry(entry),
                          title: Text(
                            entry.name.trim().isEmpty
                                ? 'Roll ${entry.roll}'
                                : entry.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            'Roll ${entry.roll}',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          trailing: IconButton(
                            tooltip: 'Remove',
                            onPressed: () => _remove(entry),
                            icon: const AppIcon(
                              PhosphorIcons.trash,
                              size: 17,
                              color: AppTheme.muted,
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: Row(
              children: [
                if (_entries.isNotEmpty)
                  TextButton(
                    onPressed: _deleteRoster,
                    child: const Text('Delete roster'),
                  ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const AppIcon(
                    PhosphorIcons.checkCircle,
                    size: 16,
                    color: AppColors.onColor,
                  ),
                  label: Text(_saving ? 'Saving…' : 'Save roster'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
