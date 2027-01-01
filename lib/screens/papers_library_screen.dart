import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../widgets/app_icon.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/paper_document.dart';
import '../models/subject_info.dart';
import '../services/paper_document_store.dart';
import '../services/paper_library.dart';
import '../services/subscription_guard.dart';
import '../models/subscription_entitlement.dart';
import '../widgets/problem_dialog.dart';
import '../theme/design_tokens.dart';
import '../widgets/td_ui.dart';
import 'omr_scanner_screen.dart';
import 'saved_paper_screen.dart';
import 'paper_editor_screen.dart';

/// Question Papers — two lists:
///  • Saved: papers saved from the in-app builder (with their answer keys) —
///    these feed the OMR scanner directly.
///  • Added: the tutor's own past/model papers uploaded as photos or PDFs
///    (view, print, share).
class PapersLibraryScreen extends StatefulWidget {
  /// Hosted by the four-tab shell (no page scaffold of its own).
  final bool embedded;

  const PapersLibraryScreen({super.key, this.embedded = false});

  @override
  State<PapersLibraryScreen> createState() => _PapersLibraryScreenState();
}

class _PapersLibraryScreenState extends State<PapersLibraryScreen>
    with WidgetsBindingObserver {
  List<PaperEntry> _entries = const [];
  List<SavedPaper> _saved = const [];
  List<PaperDocument> _docs = const [];
  bool _loading = true;
  bool _busyAdd = false;

  /// All · Drafts (editor documents) · Ready (papers with a saved key) ·
  /// Archived (photos and PDFs the teacher added).
  int _filter = 0;
  String _query = '';
  final TextEditingController _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeLibrary();
    _maybeNudgeAutoSave();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // Coming back from the one-time permission settings page?
    if (state == AppLifecycleState.resumed && _awaitingPermission) {
      _awaitingPermission = false;
      PaperBackup.permissionGranted().then((granted) {
        if (granted && mounted) {
          _snack(
            'Done — your papers are now also copied to '
            'Download/TutorsDesk, which survives uninstalling the app.',
          );
        }
      });
    }
  }

  Future<void> _initializeLibrary() async {
    // Startup already performs this restore, but doing it at the library
    // boundary as well makes direct/deep-linked entry self-healing.
    await PaperBackup.tryAutoRestore();
    await _reload();
  }

  Future<void> _reload() async {
    // These indexes are independent local files; reading them concurrently
    // avoids serial disk waits on larger libraries.
    final results = await Future.wait<Object>([
      PaperLibrary.loadEntries(),
      PaperLibrary.loadSavedPapers(),
    ]);
    final all = results[0] as List<PaperEntry>;
    final saved = results[1] as List<SavedPaper>;
    // Editor drafts are their own local file set; a failure there must not
    // hide the papers above it.
    List<PaperDocument> docs = const [];
    try {
      docs = await PaperDocumentStore.list();
    } catch (_) {
      docs = const [];
    }
    if (!mounted) return;
    setState(() {
      // Uploaded photos/PDFs, saved builder papers (with their answer keys,
      // which feed the OMR scanner) and editor drafts are three separate
      // indexes; the chips above the list decide which one is on screen.
      _entries = all.where((e) => e.kind != 'saved').toList();
      _saved = saved;
      _docs = docs;
      _loading = false;
    });
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// The standard red, animated problem dialog — every error the user must
  /// act on uses this (never a plain snackbar).
  Future<void> _problem(String title, String message, {String? detail}) =>
      showProblemDialog(
        context,
        title: title,
        message: message,
        detail: detail,
      );

  // ── Auto-save (one-time nudge) ──────────────────────────────────
  // Android deletes the app's private folder on uninstall. With the one-time
  // "All files access" permission the library is kept automatically in the
  // shared Download folder and restored on the next start — nothing manual.

  bool _awaitingPermission = false;

  Future<void> _maybeNudgeAutoSave() async {
    try {
      if (await PaperBackup.permissionGranted()) return;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('autosave_nudged') ?? false) return;
      await prefs.setBool('autosave_nudged', true);
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Keep your papers safe?'),
          content: const Text(
            'When the app is uninstalled, Android deletes your saved papers. '
            'Allow the app to keep an automatic copy in the Download folder? '
            'One-time permission — nothing to do afterwards.',
            style: TextStyle(fontSize: 13, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Allow'),
            ),
          ],
        ),
      );
      if (ok == true) {
        _awaitingPermission = true;
        await PaperBackup.requestPermission();
      }
    } catch (_) {
      // Never let the nudge break the screen.
    }
  }

  // ── Saved tab ───────────────────────────────────────────────────

  /// Opens the OMR scanner with this paper's answer key pre-loaded — the
  /// teacher does not have to fill the key manually.
  Future<void> _scanWith(SavedPaper p) async {
    if (!await SubscriptionGuard.require(context, PremiumFeature.omrScanner)) {
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OMrScannerScreen(
          initialKey: p.key,
          paperTitle: p.title,
          initialSubject: p.subject,
        ),
      ),
    );
  }

  Future<void> _showKey(SavedPaper p) async {
    const letters = ['ক', 'খ', 'গ', 'ঘ'];
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Answer key — ${p.title}', overflow: TextOverflow.ellipsis),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < p.key.length; i++)
                      Text(
                        '${i + 1}. ${letters[p.key[i] % 4]}',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
                if (p.questions.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Divider(height: 16),
                  for (var i = 0;
                      i < p.questions.length && i < p.key.length;
                      i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(
                        '${i + 1}. ${p.questions[i].text}',
                        style: const TextStyle(fontSize: 12),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteSaved(SavedPaper p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this paper?'),
        content: Text('"${p.title}" and its answer key will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await PaperLibrary.deleteEntry(p.id);
    _reload();
  }

  Widget _documentCard(PaperDocument doc) => _paperCard(
        title: doc.title.trim().isEmpty ? 'Untitled paper' : doc.title,
        meta: 'Draft · edited ${_date(doc.updatedAt)}',
        pills: [
          TdPillButton(
            icon: PhosphorIconsRegular.pencilSimple,
            label: 'Edit',
            onTap: () => _openDocument(doc),
          ),
          TdPillButton(
            icon: PhosphorIconsRegular.filePdf,
            label: 'PDF',
            onTap: () => _openDocument(doc),
          ),
        ],
        menu: const ['Delete'],
        onMenu: (value) {
          if (value == 'Delete') _deleteDocument(doc);
        },
      );

  Widget _savedPaperCard(SavedPaper p) => _paperCard(
        title: p.title.trim().isEmpty ? 'Untitled paper' : p.title,
        meta: '${p.total} Questions · Created ${_date(p.createdAt)}',
        pills: [
          TdPillButton(
            icon: PhosphorIconsRegular.key,
            label: 'Answers',
            onTap: () => _showKey(p),
          ),
          if (p.pages > 0)
            TdPillButton(
              icon: PhosphorIconsRegular.filePdf,
              label: 'PDF',
              onTap: () => _viewSaved(p),
            ),
          TdPillButton(
            icon: PhosphorIconsRegular.scan,
            label: 'Scan OMR',
            onTap: () => _scanWith(p),
          ),
        ],
        menu: const ['Delete'],
        onMenu: (value) {
          if (value == 'Delete') _deleteSaved(p);
        },
      );

  Widget _entryCard(PaperEntry e) => _paperCard(
        title: e.title.trim().isEmpty ? 'Untitled paper' : e.title,
        meta: '${e.kindLabel} · ${e.pages} '
            '${e.pages == 1 ? 'page' : 'pages'} · ${_date(e.createdAt)}',
        pills: [
          TdPillButton(
            icon: PhosphorIconsRegular.eye,
            label: 'View',
            onTap: () => _view(e),
          ),
          TdPillButton(
            icon: PhosphorIconsRegular.printer,
            label: 'Print',
            onTap: () => _print(e),
          ),
          TdPillButton(
            icon: PhosphorIconsRegular.shareNetwork,
            label: 'Share',
            onTap: () => _share(e),
          ),
        ],
        menu: const ['Delete'],
        onMenu: (value) {
          if (value == 'Delete') _delete(e);
        },
      );

  /// One card shape for every kind of paper: a title, a quiet meta line and a
  /// row of outline pills. The overflow menu holds the destructive actions so
  /// a scroll through forty papers is not a scroll through forty delete bins.
  Widget _paperCard({
    required String title,
    required String meta,
    required List<Widget> pills,
    required List<String> menu,
    required ValueChanged<String> onMenu,
  }) =>
      TdCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.cardTitle,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'More actions',
                  padding: EdgeInsets.zero,
                  icon: const TdIcon(
                    PhosphorIconsRegular.dotsThree,
                    size: 18,
                    color: AppColors.muted,
                  ),
                  onSelected: onMenu,
                  itemBuilder: (_) => [
                    for (final item in menu)
                      PopupMenuItem<String>(
                        value: item,
                        child: Text(
                          item,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.6, color: AppColors.muted),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: pills),
          ],
        ),
      );

  Future<void> _openDocument(PaperDocument doc) async {
    // Professional-only: the guard explains the lock for other plans.
    final allowed = await SubscriptionGuard.require(
      context,
      PremiumFeature.paperEditor,
      title: 'Question Paper Editor',
    );
    if (!allowed || !mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => PaperEditorScreen(document: doc)),
    );
    if (mounted) await _reload();
  }

  Future<void> _deleteDocument(PaperDocument doc) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this draft?'),
        content: Text(
          '“${doc.title}” and its saved text will be removed from this '
          'device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (go != true) return;
    await PaperDocumentStore.delete(doc.id);
    if (mounted) await _reload();
  }

  /// Opens a saved builder paper's rendered pages in the same full-screen
  /// viewer the Added tab uses (tap to zoom, swipe to turn pages).
  Future<void> _viewSaved(SavedPaper p) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SavedPaperScreen(
          entry: PaperEntry(
            id: p.id,
            title: p.title,
            subject: p.subject,
            year: '',
            kind: 'saved',
            pages: p.pages,
            createdAt: p.createdAt,
          ),
        ),
      ),
    );
  }

  // ── UI ──────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final body = _list();
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(child: body),
    );
  }

  Widget _list() => RefreshIndicator(
        color: AppColors.emerald,
        backgroundColor: AppColors.surface,
        onRefresh: _reload,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            8,
            AppSpacing.gutter,
            28,
          ),
          children: [
            _header(),
            const SizedBox(height: 14),
            TdSearchField(
              controller: _search,
              hint: 'Search question papers…',
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
            const SizedBox(height: 12),
            _filterChips(),
            const SizedBox(height: 16),
            ..._cards(),
          ],
        ),
      );

  Widget _header() => Row(
        children: [
          const Expanded(child: Text('Papers', style: AppTypography.display)),
          Tooltip(
            message: 'Add a paper',
            child: Material(
              color: AppColors.surface,
              shape: const CircleBorder(
                side: BorderSide(color: AppColors.hairline),
              ),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _busyAdd ? null : _addDialog,
                child: const SizedBox(
                  width: 34,
                  height: 34,
                  child: Center(
                    child: TdIcon(
                      PhosphorIconsRegular.plus,
                      size: 16,
                      color: AppColors.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );

  Widget _filterChips() {
    const labels = ['All', 'Drafts', 'Ready', 'Archived'];
    return SizedBox(
      height: 32,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: labels.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) => TdChip(
          label: labels[i],
          selected: _filter == i,
          onTap: () => setState(() => _filter = i),
        ),
      ),
    );
  }

  bool _matches(String title) =>
      _query.isEmpty || title.toLowerCase().contains(_query);

  List<Widget> _cards() {
    if (_loading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 26),
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: AppColors.emerald,
              ),
            ),
          ),
        ),
      ];
    }
    final cards = <Widget>[];
    if (_filter == 0 || _filter == 1) {
      for (final doc in _docs.where((d) => _matches(d.title))) {
        cards.add(_documentCard(doc));
      }
    }
    if (_filter == 0 || _filter == 2) {
      for (final paper in _saved.where((p) => _matches(p.title))) {
        cards.add(_savedPaperCard(paper));
      }
    }
    if (_filter == 0 || _filter == 3) {
      for (final entry in _entries.where((e) => _matches(e.title))) {
        cards.add(_entryCard(entry));
      }
    }
    if (cards.isEmpty) {
      return [
        TdEmptyState(
          icon: PhosphorIconsRegular.files,
          title: _query.isEmpty ? 'No papers here yet' : 'Nothing matches',
          message: _query.isEmpty
              ? 'Create a paper, or add your own board and model papers as '
                  'photos or a PDF. They all land in this list.'
              : 'Try a shorter search, or switch the filter above.',
          action: _query.isEmpty
              ? SizedBox(
                  width: 180,
                  child: TdPrimaryButton(
                    label: 'Add a paper',
                    onPressed: _busyAdd ? null : _addDialog,
                  ),
                )
              : null,
        ),
      ];
    }
    return [
      for (final card in cards)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: card),
    ];
  }

  // ── Added tab (photos / PDFs — unchanged behaviour) ─────────────

  Future<void> _addDialog() async {
    final titleCtrl = TextEditingController();
    final otherSubjectCtrl = TextEditingController();
    String subject = allSubjects.first.bengaliName;
    final yearCtrl = TextEditingController(text: '2026');
    const other = 'অন্যান্য';
    final formKey = GlobalKey<FormState>();

    await showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setDialog) => AlertDialog(
          title: const Text('নতুন প্রশ্নপত্র যোগ করো'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'শিরোনাম (যেমন: মডেল পরীক্ষা ১ — গণিত)',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Enter a title'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: subject,
                    decoration: const InputDecoration(labelText: 'বিষয়'),
                    items: [...allSubjects.map((s) => s.bengaliName), other]
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (v) => setDialog(() => subject = v ?? subject),
                  ),
                  if (subject == other) ...[
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: otherSubjectCtrl,
                      decoration: const InputDecoration(
                        labelText: 'বিষয়ের নাম',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: yearCtrl,
                    decoration: const InputDecoration(labelText: 'বছর'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              icon: const AppDuotoneIcon(
                PhosphorIcons.cameraDuotone,
                color: AppColors.onColor,
                secondaryColor: AppColors.light,
                size: 18,
              ),
              label: const Text('From photos'),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(c);
                await _addFromPhotos(
                  title: titleCtrl.text.trim(),
                  subject: subject == other
                      ? (otherSubjectCtrl.text.trim().isEmpty
                          ? 'অন্যান্য'
                          : otherSubjectCtrl.text.trim())
                      : subject,
                  year: yearCtrl.text.trim(),
                );
              },
            ),
            FilledButton.icon(
              icon: const AppDuotoneIcon(
                PhosphorIcons.filePdfDuotone,
                color: AppColors.onColor,
                secondaryColor: AppColors.light,
                size: 18,
              ),
              label: const Text('From PDF'),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(c);
                await _addFromPdf(
                  title: titleCtrl.text.trim(),
                  subject: subject == other
                      ? (otherSubjectCtrl.text.trim().isEmpty
                          ? 'অন্যান্য'
                          : otherSubjectCtrl.text.trim())
                      : subject,
                  year: yearCtrl.text.trim(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addFromPhotos({
    required String title,
    required String subject,
    required String year,
  }) async {
    try {
      setState(() => _busyAdd = true);
      final picked = await ImagePicker().pickMultiImage(
        imageQuality: 90,
        maxWidth: 4096,
      );
      if (picked.isEmpty) return;
      final bytes = <Uint8List>[];
      for (final f in picked) {
        bytes.add(await f.readAsBytes());
      }
      await PaperLibrary.addFromImages(
        title: title,
        subject: subject,
        year: year,
        pages: bytes,
      );
      _snack('${bytes.length}-page paper added.');
      await _reload();
    } catch (e) {
      await _problem('Could not add paper', '$e');
    } finally {
      if (mounted) setState(() => _busyAdd = false);
    }
  }

  Future<void> _addFromPdf({
    required String title,
    required String subject,
    required String year,
  }) async {
    try {
      setState(() => _busyAdd = true);
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (result == null || result.files.isEmpty) return;
      final path = result.files.single.path;
      if (path == null) {
        await _problem(
          'PDF not found',
          'The stored PDF for this paper could not be found.',
        );
        return;
      }
      final bytes = await File(path).readAsBytes();
      await PaperLibrary.addFromPdf(
        title: title,
        subject: subject,
        year: year,
        bytes: bytes,
      );
      _snack('PDF paper added.');
      await _reload();
    } catch (e) {
      await _problem('Could not add paper', '$e');
    } finally {
      if (mounted) setState(() => _busyAdd = false);
    }
  }

  Future<void> _view(PaperEntry e) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SavedPaperScreen(entry: e)),
    );
  }

  Future<void> _print(PaperEntry e) async {
    try {
      await PaperLibrary.printEntry(e);
    } catch (err) {
      await _problem('Could not print', '$err');
    }
  }

  Future<void> _share(PaperEntry e) async {
    try {
      await PaperLibrary.shareEntry(e);
    } catch (err) {
      await _problem('Could not share', '$err');
    }
  }

  Future<void> _delete(PaperEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('মুছে ফেলা হবে?'),
        content: Text('"${e.title}" will be permanently deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await PaperLibrary.deleteEntry(e.id);
    _reload();
  }

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

/// Full-screen page pager for photo papers.
