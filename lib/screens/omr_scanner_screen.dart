import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import '../widgets/app_icon.dart';
import '../widgets/motion_policy.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../services/omr/omr_batch.dart';
import '../services/omr/omr_geometry.dart';
import '../services/omr/omr_overlay_palette.dart';
import '../services/omr/omr_qr.dart';
import '../services/omr/omr_roster.dart';
import '../services/omr/omr_layout_hint.dart';
import '../services/omr/omr_scanner.dart';
import '../services/omr/omr_store.dart';
import 'omr_analytics_screen.dart';
import 'omr_exam_history_screen.dart';
import 'omr_live_scan_screen.dart';
import 'omr_roster_sheet.dart';
import '../services/app_settings.dart';
import '../services/app_version.dart';
import '../services/app_style.dart';
import '../services/paper_library.dart';
import '../services/paper_pdf.dart';
import '../services/subscription_guard.dart';
import '../models/subscription_entitlement.dart';
import '../theme/app_theme.dart';
import '../theme/design_tokens.dart';
import '../widgets/app_button.dart';
import '../widgets/glass_card.dart';
import '../widgets/problem_dialog.dart';
import '../widgets/workflow_progress.dart';
import '../widgets/omr_answer_review.dart';
import '../widgets/td_ui.dart';

/// OMR স্ক্যানার — ফটো থেকে ভরাট করা OMR শিট পড়ে, answer key-এর
/// সাথে মিলিয়ে মার্ক করে এবং ছাপার-যোগ্য স্কোর কার্ড দেয়।
class OMrScannerScreen extends StatefulWidget {
  /// Pre-loaded answer key (option index per question) — passed when the
  /// tutor scans a paper they just generated in the app.
  final List<int>? initialKey;

  /// Paper title used on the scorecard (and for the key draft).
  final String paperTitle;

  /// Subject name, pre-filled when the scanner is opened from a saved paper.
  final String initialSubject;

  /// Open straight on the camera with the paper used last time.
  ///
  /// This is what the home screen's "Scan OMR" wants: a tutor marking a
  /// stack of sheets should never have to walk through a setup form to get
  /// to the shutter. When no paper or key has been saved yet, the setup
  /// screen is exactly the right first stop, so it is shown instead.
  final bool autoScan;

  const OMrScannerScreen({
    super.key,
    this.initialKey,
    this.paperTitle = '',
    this.initialSubject = '',
    this.autoScan = false,
  });

  @override
  State<OMrScannerScreen> createState() => _OMrScannerScreenState();
}

class _OMrScannerScreenState extends State<OMrScannerScreen> {
  static const _letters = ['ক', 'খ', 'গ', 'ঘ'];

  // ── Overlay palette ────────────────────────────────────────────────
  // Shared with every legend that explains the markers (see
  // [OmrOverlayColors]); keep the names local so the painter below reads
  // the same as it always did.
  static const _ovCorrect = OmrOverlayColors.correct;
  static const _ovWrong = OmrOverlayColors.wrong;
  static const _ovReview = OmrOverlayColors.review;
  static const _ovBlank = OmrOverlayColors.blank;
  static const _ovIdentity = OmrOverlayColors.identity;
  static const _ovSet = OmrOverlayColors.set;

  Uint8List? _photoBytes;
  ui.Image? _photoImage;

  int _total = 30;
  late List<int> _key;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _subjectCtrl;

  bool _busy = false;
  bool _accessChecked = false;
  int _step = 0;

  /// True once the reviewed sheet has been written to the scan history. The
  /// score card, verdict grid and print/save block only appear after that,
  /// so a provisional read can never be printed or filed by mistake.
  bool _saved = false;

  /// Why the last read failed, shown inline in the Scan step: the tutor gets
  /// a retake prompt that stays on screen instead of a dialog they can only
  /// dismiss.
  String? _scanHint;
  String? _activeRecordId;
  OmScanResult? _result;

  OmGraded? _graded;
  Uint8List? _overlayJpg;
  int? _scanMs;

  List<OmScanRecord> _history = const [];

  // ── batch (whole-class) scan state ──
  bool _batchMode = false;
  List<OmScanRecord> _batch = [];

  /// Result overlays accumulated during a camera batch (one per _batch
  /// entry; null when a sheet's overlay could not be rendered).
  List<Uint8List?> _batchOverlays = [];
  String? _batchProgress;
  List<OmScanRecord>? _batchDone;

  /// Overlays for _batchDone (parallel list — same index, may be null).
  List<Uint8List?> _batchDoneOverlays = const [];

  // ── camera-first sitting (the batch that runs on the live screen) ──
  /// The paper and key the camera is grading against, echoed into the pill
  /// under the preview and updated whenever it changes.
  final ValueNotifier<String> _pillText = ValueNotifier<String>('');

  /// Saved-paper id of the current paper ('' when the sheet was printed
  /// from a title or nothing is saved).
  String _paperId = '';

  /// Set code of the current paper ('ক' … 'ঘ', '' when none) — the sheet's
  /// QR carries the same letter, so a mismatch is visible immediately.
  String _setCode = '';

  /// Batch mode is on by default whenever a paper and key are loaded.
  bool _autoBatch = true;

  /// The sitting being filled: paper, key and every sheet scanned so far.
  OmBatchSession? _session;

  /// A count worth rescanning at when the read did not match the chosen
  /// layout (a two-column master scanned as a one-column count).
  int? _layoutHint;

  /// The class roster the sitting is graded against, when one is linked.
  OmRoster? _roster;

  /// Each sheet's scan result and photo, kept for the session only, so a
  /// flagged sheet can be re-opened in the tap-to-correct editor with its
  /// bubbles drawn — the stored record is not enough for that.
  final Map<String, OmScanResult> _liveResults = {};
  final Map<String, Uint8List> _livePhotos = {};
  final Map<String, Uint8List> _liveOverlays = {};

  @override
  void initState() {
    super.initState();
    AppStyle.mood.value = WorkspaceMood.omr;
    final seed = widget.initialKey;
    if (seed != null && seed.isNotEmpty) {
      _total = seed.length;
      _key = List<int>.of(seed);
    } else {
      _key = List<int>.filled(30, -1);
    }
    // Default name from Settings fills the title when no paper is chosen.
    _titleCtrl = TextEditingController(
      text: widget.paperTitle.isNotEmpty
          ? widget.paperTitle
          : AppSettings.defaultName,
    );
    _subjectCtrl = TextEditingController(text: widget.initialSubject);
    _loadHistory();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final allowed = await SubscriptionGuard.require(
        context,
        PremiumFeature.omrScanner,
      );
      if (!mounted) return;
      if (!allowed) {
        Navigator.of(context).maybePop();
        return;
      }
      setState(() => _accessChecked = true);
      unawaited(_bootForCamera());
    });
  }

  /// Restores the paper used last time and, when the screen was opened from
  /// "Scan OMR", goes straight to the camera with it.
  Future<void> _bootForCamera() async {
    // A screen opened *for a paper* (the paper library passes its key)
    // keeps that paper: only the plain "Scan OMR" entry restores last time's.
    if (widget.initialKey != null) {
      _refreshPill();
      await _bootRoster();
      return;
    }
    final last = await OmrStore.loadLastScan(decode: OmLastScan.fromJson);
    if (!mounted) return;
    if (last != null && last.usable) {
      _applyLastScan(last);
      await _bootRoster();
      if (widget.autoScan) await _startBatch();
      return;
    }
    // No scan yet, but a drafted key or a saved paper is already a complete
    // setup: "Scan OMR" goes to the shutter instead of the form. Only a
    // genuinely empty app starts on Paper & key.
    final restored = await _bootFromSavedSetup();
    await _bootRoster();
    if (!restored) _refreshPill();
    if (widget.autoScan && restored) await _startBatch();
  }

  /// Restores the answer key from a saved paper or a key draft.
  ///
  /// Returns true when the key is complete and the scanner can grade, which is
  /// what lets the camera-first entry skip the setup form. A paper whose key is
  /// still half-filled is deliberately ignored: starting a batch with it would
  /// stop at "answer key incomplete".
  Future<bool> _bootFromSavedSetup() async {
    bool complete(List<int> key, int total) =>
        total > 0 &&
        key.length >= total &&
        key.take(total).every((k) => k >= 0);
    try {
      final draft = await OmrStore.loadKeyDraft();
      if (!mounted) return false;
      if (draft != null && complete(draft.key, draft.total)) {
        setState(() {
          _total = draft.total;
          _key = draft.key.take(draft.total).toList();
          if (draft.paperTitle.trim().isNotEmpty) {
            _titleCtrl.text = draft.paperTitle;
          }
        });
        _refreshPill();
        return true;
      }
      final papers = await PaperLibrary.loadSavedPapers();
      if (!mounted) return false;
      SavedPaper? ready;
      for (final paper in papers) {
        if (complete(paper.key, paper.total)) {
          ready = paper;
          break;
        }
      }
      if (ready == null) return false;
      final paper = ready;
      setState(() {
        _total = paper.total;
        _key = paper.key.take(paper.total).toList();
        _titleCtrl.text = paper.title;
        _subjectCtrl.text = paper.subject;
        _paperId = paper.id;
        _setCode = paper.setCode;
      });
      _refreshPill();
      return true;
    } catch (_) {
      // Anything unreadable falls back to the setup form.
      return false;
    }
  }

  /// The roster to grade names against: the sitting's own batch, or the one
  /// used last — a teacher who set up "HSC 27" yesterday wants the toast to
  /// say the student's name today without doing it again.
  Future<void> _bootRoster() async {
    final batch = _session?.batchName ?? '';
    final name = batch.trim().isNotEmpty
        ? batch.trim()
        : await OmrStore.loadLastRosterName();
    if (name == null || name.trim().isEmpty) {
      if (mounted && _roster != null) setState(() => _roster = null);
      return;
    }
    final json = await OmrStore.loadRoster(name);
    if (!mounted) return;
    final roster = json == null ? null : OmRoster.fromJson(json);
    setState(() => _roster = roster == null || roster.isEmpty ? null : roster);
  }

  /// Links, edits or unlinks the sitting's roster. The live camera reads the
  /// names straight off [_roster], so a link made mid-sitting shows up in
  /// the very next toast.
  void _linkRoster(OmRoster? roster) {
    setState(() => _roster = roster);
    final name = roster?.batchName ?? '';
    final session = _session;
    if (session != null) {
      _session = session.withBatchName(name);
      unawaited(OmrStore.saveSession(_session!.toJson()));
    }
    unawaited(OmrStore.saveLastRosterName(name));
  }

  /// The roster editor, opened from the hub rather than from a summary.
  Future<void> _editRoster() async {
    final roster = await showOmRosterEditor(
      context,
      batchName: _roster?.batchName ?? _session?.batchName ?? '',
    );
    if (roster == null || !mounted) return;
    _linkRoster(roster);
  }

  /// Exam history from the hub, with the same summary every finished sitting
  /// gets.
  Future<void> _openExamHistory() async {
    await openOmExamHistory(context, onOpen: openOmArchivedExam);
    if (mounted) await _bootRoster();
  }

  void _applyLastScan(OmLastScan last) {
    setState(() {
      _total = last.total;
      _key = List<int>.of(last.key);
      if (last.paperTitle.trim().isNotEmpty) _titleCtrl.text = last.paperTitle;
      _subjectCtrl.text = last.subject;
      _paperId = last.paperId;
      _setCode = last.setCode;
      _autoBatch = last.batchMode;
    });
    _refreshPill();
  }

  /// The pill text and the stored "open with this next time" state.
  OmLastScan _lastScanConfig() => OmLastScan(
        paperId: _paperId,
        paperTitle: _titleCtrl.text.trim(),
        subject: _subjectCtrl.text.trim(),
        setCode: _setCode,
        total: _total,
        key: List<int>.of(_key),
        batchMode: _autoBatch,
        savedAt: DateTime.now(),
      );

  void _refreshPill() => _pillText.value = _lastScanConfig().pill;

  bool get _isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  Future<bool> _canUseScanner() =>
      SubscriptionGuard.require(context, PremiumFeature.omrScanner);

  Future<void> _loadHistory() async {
    final h = await OmrStore.loadHistory();
    if (mounted) setState(() => _history = h);
  }

  @override
  void dispose() {
    _pillText.dispose();
    _titleCtrl.dispose();
    _subjectCtrl.dispose();
    super.dispose();
  }

  // ── photo ─────────────────────────────────────────────────────────

  Future<void> _pickPhoto(ImageSource source) async {
    if (!await _canUseScanner()) return;
    try {
      final xfile = await ImagePicker().pickImage(
        source: source,
        imageQuality: 90,
        maxWidth: 4096,
      );
      if (xfile == null) return;
      final bytes = await xfile.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (!mounted) return; // picker + decode can outlive the screen
      setState(() {
        _photoBytes = bytes;
        _photoImage = frame.image;
        _result = null;
        _graded = null;
        _overlayJpg = null;
        _activeRecordId = null;
        _saved = false;
        _scanHint = null;
      });
    } catch (e) {
      await _problem('Could not load image', '$e');
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// The standard red, animated problem dialog — every error the user must
  /// act on uses this (never a plain snackbar).
  Future<void> _problem(String title, String message, {String? detail}) {
    if (!mounted) return Future<void>.value();
    return showProblemDialog(
      context,
      title: title,
      message: message,
      detail: detail,
    );
  }

  /// Primary capture path: Google's ML Kit document scanner — live corner
  /// tracking, auto-capture and a crop step, all inside Google's own
  /// scanner UI. It hands back an already-rectified page, so the OMR read
  /// only has to find the four corner marks on a straight sheet (or none
  /// at all — a markless page aligns on its own edges).
  ///
  /// The scanner UI and models live in an installable Google Play
  /// services "module", so the phone is asked about it before launch and
  /// every failure mode is explained instead of crashing the native side:
  ///   ready            → launch the scanner
  ///   downloadable     → offer the one-time download
  ///   no scanner API   → Play services update dialog
  ///
  /// filter mode (not full): full mode additionally downloads Google's
  /// stain/finger-cleaning ML models from Play services — an extra
  /// failure point for clean printed OMR sheets that never use it.
  Future<void> _openCamera() async {
    // ML Kit's document scanner is Android-only. Windows uses the app's
    // webcam preview and manual shutter instead of invoking Play services.
    if (_isDesktop) {
      await _openLiveScan();
      return;
    }
    if (!await _canUseScanner()) return;
    if (_key.any((k) => k < 0)) {
      await _problem(
        'Answer key incomplete',
        'Complete the answer key first — or tap "Use saved paper".',
      );
      return;
    }
    final (status, statusError) = await _scannerModuleStatus();
    if (status == -2) {
      // The scanner client could not even be constructed on this phone.
      // Show the installed Play services version and the exact error so
      // the cause is visible, not guessed.
      final v = await _gmsVersion();
      final version = v > 0 ? ' (version ${_fmtGmsVersion(v)})' : '';
      await _googleScannerUnavailable(
        'The Google scanner could not be initialized on this phone'
        '$version.',
        detail: statusError ?? 'The scanner client failed to construct.',
      );
      return;
    }
    if (status == 0) {
      // The scanner module is not on this phone yet — offer the
      // one-time download before launching.
      final download = await _offerScannerModuleDownload();
      if (download != true) return; // not downloaded / cancelled
    }
    try {
      final scanner = DocumentScanner(
        options: DocumentScannerOptions(
          documentFormats: {DocumentFormat.jpeg},
          mode: ScannerMode.filter,
          pageLimit: 1,
          isGalleryImport: false,
        ),
      );
      try {
        final result = await scanner.scanDocument();
        final images = result.images;
        if (images == null || images.isEmpty) return; // cancelled
        // The page comes back straight and cropped to the sheet's
        // edges — the scan may anchor on the page boundary when the
        // sheet has no (or too few) printed corner marks.
        await _loadAndScan(images.first, rectified: true);
      } finally {
        await scanner.close();
      }
    } catch (e) {
      if (!mounted) return;
      final why = e.toString().replaceFirst('PlatformException(', '');
      // Closing the Google scanner without a photo is a normal exit, not a
      // failure ("Operation cancelled"), so it must not show an error.
      if (why.toLowerCase().contains('cancel')) return;
      await _googleScannerUnavailable(
        'It could not start on this phone. Updating Google Play '
        'services usually fixes this.',
        detail: why,
      );
    }
  }

  /// Google scanner module status on this phone: 1 = ready, 0 =
  /// downloadable from Play services, -1 = unknown (query failed — try
  /// the launch anyway and let the real error surface), -2 = the scanner
  /// client could not be constructed. The second value carries the
  /// underlying error text when there is one.
  Future<(int, String?)> _scannerModuleStatus() async {
    try {
      final m = await _appChannel.invokeMethod<dynamic>('scannerModuleStatus');
      if (m is Map) {
        return ((m['status'] as int?) ?? -1, m['error'] as String?);
      }
      return (-1, null);
    } catch (_) {
      return (-1, null);
    }
  }

  /// Installed Play services version code (0 = none installed).
  Future<int> _gmsVersion() async {
    try {
      final v = await _appChannel.invokeMethod<int>('gmsVersion');
      return v ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Best-effort human form of a Play services version code
  /// (e.g. 233119325 → "23.31.19 (build 325)").
  static String _fmtGmsVersion(int v) {
    final s = v.toString();
    if (s.length == 9) {
      return '${s.substring(0, 2)}.${s.substring(2, 4)}.${s.substring(4, 6)}'
          ' (build ${s.substring(6)})';
    }
    if (s.length == 8) {
      return '${s.substring(0, 2)}.${s.substring(2, 4)}.${s.substring(4, 8)}';
    }
    return s;
  }

  /// Asks to download the scanner module from Play services; returns
  /// true only when the module is ready afterwards (downloaded, or
  /// already there). Anything else means "do not launch the scanner".
  Future<bool?> _offerScannerModuleDownload() async {
    if (!mounted) return null;
    final proceed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Text('Download scanner module'),
        content: const Text(
          'The Google scanner keeps its scanning module inside Google '
          'Play services, and this phone does not have it yet. '
          'Downloading it is a one-time step of a few megabytes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Download'),
          ),
        ],
      ),
    );
    if (proceed != true) return proceed;
    if (!mounted) return null;
    // Busy dialog for the download; PopScope keeps the back button from
    // dismissing it mid-download, and the code below closes it.
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: const AlertDialog(
            title: Text('Downloading scanner…'),
            content: Row(
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: ActivityIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Text('This can take a moment on slow connections.'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    bool ok;
    String? failedWhy;
    try {
      final r = await _appChannel.invokeMethod<int>('installScannerModule');
      ok = r == 0 || r == 1; // already installed, or downloaded
    } catch (e) {
      ok = false;
      failedWhy = e.toString().replaceFirst('PlatformException(', '');
    }
    if (mounted) Navigator.of(context).pop(); // busy dialog
    if (!ok) {
      await _googleScannerUnavailable(
        'The scanner module could not be downloaded from Play services.',
        detail: failedWhy,
      );
      return null;
    }
    return true;
  }

  /// Shown when the Google scanner cannot start. The only fix offered is
  /// the Play Store update; the next Camera tap tries the scanner again.
  Future<void> _googleScannerUnavailable(
    String reason, {
    String? detail,
  }) async {
    if (!mounted) return;
    // Professional problem popup (scale+fade card, red blinking warning
    // icon) so this failure can't be missed.
    await showProblemDialog(
      context,
      title: 'Google scanner unavailable',
      message: reason,
      detail: detail != null ? 'Error: $detail' : null,
      dismissible: false,
      actions: [
        ProblemAction(
          'Open Play Store',
          () async {
            try {
              await _appChannel.invokeMethod('openPlayServices');
            } catch (_) {}
          },
          primary: true,
        ),
        ProblemAction('Close', () {}),
      ],
    );
  }

  static const MethodChannel _appChannel = MethodChannel(
    'com.tutorsdesk.app/storage',
  );

  /// Guided live-camera capture: the in-app preview shows an A4 guide,
  /// sheet/marks/sharp indicators and auto-captures a steady frame.
  Future<void> _openLiveScan() async {
    if (!await _canUseScanner()) return;
    if (_key.any((k) => k < 0)) {
      await _problem(
        'Answer key incomplete',
        'Complete the answer key first — or tap "Use saved paper".',
      );
      return;
    }
    if (!mounted) return;
    final result = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const OmLiveScanScreen()));
    if (result == null) return;
    if (result == 'system') {
      unawaited(_pickPhoto(ImageSource.camera));
      return;
    }
    await _loadAndScan(result);
  }

  Future<void> _loadAndScan(String path, {bool rectified = false}) async {
    try {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (!mounted) return;
      setState(() {
        _photoBytes = bytes;
        _photoImage = frame.image;
        _result = null;
        _graded = null;
        _overlayJpg = null;
      });
      unawaited(_scan(rectified: rectified));
    } catch (e) {
      await _problem('Could not load photo', '$e');
    }
  }

  // ── key editor ────────────────────────────────────────────────────

  void _setTotal(int total) {
    setState(() {
      final old = _key;
      _total = total;
      _key = List<int>.filled(total, -1);
      for (var i = 0; i < total && i < old.length; i++) {
        _key[i] = old[i];
      }
      _result = null;
      _graded = null;
      _layoutHint = null;
    });
  }

  int get _keyDone => _key.where((k) => k >= 0).length;

  // ── scan ──────────────────────────────────────────────────────────

  Future<void> _scan({bool rectified = false}) async {
    if (!await _canUseScanner()) return;
    final photo = _photoBytes;
    if (photo == null) {
      await _problem(
        'No sheet to scan',
        'Take a clear photo of the OMR sheet first.',
      );
      return;
    }
    if (_key.any((k) => k < 0)) {
      await _problem(
        'Answer key incomplete',
        '${_total - _keyDone} answer key question(s) still empty.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _result = null;
      _graded = null;
    });
    try {
      final sw = Stopwatch()..start();
      final res = await _runOmScan(photo, rectified: rectified);
      if (!res.ok) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _scanHint = res.error ?? 'This sheet could not be read.';
        });
        if (mounted) {
          await showProblemDialog(
            context,
            title: 'Could not read this OMR sheet',
            message: res.error ?? 'Scan failed',
            detail:
                'Keep all four corner marks visible, lay the sheet flat, and '
                'scan in even light. Version $kAppVersion',
            actions: [
              ProblemAction('Retake', () => _openCamera(), primary: true),
              const ProblemAction('Close', _noopOmr),
            ],
          );
        }
        return;
      }
      final graded = OMrScanner.grade(res, _key);
      _scanMs = sw.elapsedMilliseconds;
      final overlay = await _buildOverlay(res, graded);
      // Results remain provisional until the teacher reviews and confirms them.
      if (!mounted) return;
      setState(() {
        _step = 2;
        _saved = false;
        _scanHint = null;
        _activeRecordId = null;
        _result = res;
        _graded = graded;
        _overlayJpg = overlay;
        _busy = false;
        // A poor read on a one-column count is usually the wrong layout, not
        // a bad photo: offer the two-column master the sheet was printed as.
        _layoutHint = omrLayoutSuggestion(
          total: _total,
          blank: graded.blank,
          unclear: graded.needsReview.where((r) => r).length,
        );
      });
      unawaited(_loadHistory());
    } on OmDecodeException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (mounted) {
        await showProblemDialog(
          context,
          title: 'Image could not be read',
          message: e.detail,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (mounted) {
        await showProblemDialog(
          context,
          title: 'Scan error',
          message: '$e',
          detail: 'Version $kAppVersion',
        );
      }
    }
  }

  /// Rescans at [total]: the count the sheet's printed grid actually uses.
  ///
  /// A saved paper of that size is loaded when one matches (same title, or the
  /// only paper with that many questions), so the key comes with it and the
  /// rescan runs immediately. Without a matching paper the teacher lands on
  /// Paper & key at the new count, with the photo kept.
  Future<void> _rescanAt(int total) async {
    var restored = false;
    try {
      final papers = await PaperLibrary.loadSavedPapers();
      final title = _titleCtrl.text.trim().toLowerCase();
      final sameSize = papers.where((p) => p.total == total).toList();
      SavedPaper? match;
      for (final paper in sameSize) {
        if (paper.title.trim().toLowerCase() == title) {
          match = paper;
          break;
        }
      }
      if (match == null && sameSize.length == 1) match = sameSize.first;
      if (match != null) {
        final paper = match;
        setState(() {
          _total = paper.total;
          _key = List<int>.of(paper.key);
          _titleCtrl.text = paper.title;
          _subjectCtrl.text = paper.subject;
          _paperId = paper.id;
          _setCode = paper.setCode;
          _layoutHint = null;
          _result = null;
          _graded = null;
          _saved = false;
        });
        _refreshPill();
        restored = true;
      }
    } catch (_) {
      // A paper library that cannot be read simply falls back to setup.
    }
    if (!mounted) return;
    if (!restored) {
      _setTotal(total);
      setState(() => _step = 0);
      _snack(
        'Set to $total questions. Load the paper\'s answer key, then scan the '
        'same photo again.',
      );
      return;
    }
    if (_photoBytes == null) {
      setState(() => _step = 0);
      await _openLiveScan();
      return;
    }
    await _scan();
  }

  /// Runs the scan in a background isolate, and — if that isolate cannot
  /// decode the image (a quirk of some Android builds; the UI isolate has
  /// already decoded these exact bytes for the preview, so it can) —
  /// retries the same scan on the UI isolate. A second or two of jank
  /// in exchange for a correct result.
  Future<OmScanResult> _runOmScan(
    Uint8List photo, {
    required bool rectified,
  }) async {
    try {
      return await compute(
        omrScanIsolateEntry,
        OmScanRequest(photo, _total, rectified),
      );
    } on OmDecodeException {
      return OMrScanner.scan(photo, total: _total, rectified: rectified);
    }
  }

  OmScanRecord _recordOf(OmScanResult res, OmGraded g, {String? id}) =>
      OmScanRecord(
        id: id ?? 's_${DateTime.now().microsecondsSinceEpoch}',
        date: DateTime.now(),
        paperTitle: _titleCtrl.text.trim().isEmpty
            ? AppSettings.defaultName
            : _titleCtrl.text.trim(),
        subjectName: _subjectCtrl.text.trim(),
        roll: res.roll,
        registration: res.registration,
        // Prefill off (Settings) → ignore the sheet's printed codes.
        subjectCode: AppSettings.omrPrefill ? res.subjectCode : '',
        setCode: AppSettings.omrPrefill && res.setCode >= 0
            ? _letters[res.setCode]
            : '—',
        total: _total,
        score: g.score,
        correct: g.correct,
        wrong: g.wrong,
        blank: g.blank,
        ambiguous: g.ambiguous,
        answers: List.of(res.answers),
        correctedIndices: res.correctedIndices,
        key: List.of(_key),
        durationMs: _scanMs ?? 0,
        // What the review queue needs to find this sheet again: the
        // questions the reader flagged and the panels it could not read.
        reviewIndices: [
          for (var i = 0; i < g.needsReview.length; i++)
            if (g.needsReview[i]) i,
        ],
        unclearBits: OmSheetFlags.bitsFor(
          roll: res.roll,
          registration: res.registration,
          subjectCode: AppSettings.omrPrefill ? res.subjectCode : '',
          setCode: AppSettings.omrPrefill && res.setCode >= 0
              ? _letters[res.setCode]
              : '—',
          prefill: AppSettings.omrPrefill,
        ),
      );

  /// Draws the verdict on top of the photo: each marked bubble gets a
  /// filled circle in the verdict colour (green = correct, red = wrong,
  /// orange = double-marked, grey = blank row), exactly the size of the
  /// sheet's own printed bubble; a wrong/blank question also gets a
  /// filled green disc on the correct option.
  Future<Uint8List?> _buildOverlay(
    OmScanResult res,
    OmGraded g, {
    Uint8List? photoBytes,
  }) async {
    // Batch items are scanned from their own photos, not the current
    // _photoBytes — decode the item's bytes when given.
    // When the scan produced an auto-cropped (rectified) sheet, prefer
    // that: the user gets the same "cropped sheet" look the camera
    // scanner gives, and markers are placed in plain page coordinates.
    ui.Image? img;
    bool cropped = false;
    if (res.rectifiedJpeg != null) {
      try {
        final frame = await (await ui.instantiateImageCodec(
          res.rectifiedJpeg!,
        ))
            .getNextFrame();
        img = frame.image;
        cropped = true;
      } catch (_) {
        img = null;
      }
    }
    if (img == null) {
      if (photoBytes != null) {
        try {
          final frame = await (await ui.instantiateImageCodec(
            photoBytes,
          ))
              .getNextFrame();
          img = frame.image;
        } catch (_) {
          img = null;
        }
      } else {
        img = _photoImage;
      }
    }
    if (img == null) return null;
    // A photo-mode result without a work grid gives the homography
    // nothing to scale from; bail instead of dividing by zero.
    if (!cropped && (res.workWidth <= 0 || res.workHeight <= 0)) return null;
    try {
      const maxSide = 1500.0;
      final s = maxSide / math.max(img.width, img.height);
      final w = (img.width * s).round();
      final h = (img.height * s).round();
      // Cropped image is A4-proportioned (page space); the original
      // photo is the work grid — the two need their own display factors.
      //
      // One factor *per axis*, never a single `k`: the rectified JPEG is
      // rendered as round(pageW·s) × round(pageH·s) and then drawn at
      // w × h, so a page point lands at exactly pageX·w/pageW and
      // pageY·h/pageH. Reusing the horizontal factor for Y (the old
      // `pagePt * k`) drew every marker slightly above its bubble, and
      // the error grew with distance from the top-left corner — the
      // "ink highlighter is a bit off" look on tall sheets.
      final kx = cropped ? w / OMrGeometry.pageW : w / res.workWidth.toDouble();
      final ky =
          cropped ? h / OMrGeometry.pageH : h / res.workHeight.toDouble();
      // A printed bubble is a circle; the two factors differ only by
      // canvas rounding, so one isotropic factor keeps rings round.
      final kr = (kx + ky) / 2;
      final geo = OMrGeometry(_total);
      // Marker placement: cropped mode maps page points straight to the
      // display; photo mode runs them through the scan's homography
      // (page → work px) first. The result is scaled per axis either way.
      //
      // [panel] carries the per-panel residual the scanner measured for
      // that printed panel (`col0`…, `roll`, `reg`, `subj`, `set`). The
      // sampler applied it to place its own discs, so the overlay must
      // apply the same shift — otherwise the markers sit a few pixels off
      // the bubbles on a curled sheet while the read itself is exact.
      // Cropped pages are a pure page-space scale and take no shift.
      final shifts = res.panelShifts;
      Offset _mp(Offset pagePt, {String? panel}) {
        var x = pagePt.dx, y = pagePt.dy;
        if (!cropped && panel != null) {
          final s = shifts[panel];
          if (s != null && s.length >= 2) {
            x += s[0];
            y += s[1];
          }
        }
        if (cropped) return Offset(x * kx, y * ky);
        final p = OMrScanner.applyHomography(res.homography, Offset(x, y));
        return Offset(p.dx * kx, p.dy * ky);
      }

      // Display radius of the printed bubble centred at pagePt.
      //
      // Cropped mode is a pure scale, so page radius × kx is exact. Photo
      // mode measures the circle *through* the homography: the page point
      // one bubble radius to the right of the centre, mapped into the
      // photo, gives the radius the lens actually drew there — smaller on
      // a receding edge, larger close to the camera, instead of one
      // page-wide average.
      double _mr(Offset pagePt) {
        if (cropped) return OMrGeometry.bubbleRadiusPx * kx;
        final c = OMrScanner.applyHomography(res.homography, pagePt);
        final e = OMrScanner.applyHomography(
          res.homography,
          Offset(pagePt.dx + OMrGeometry.bubbleRadiusPx, pagePt.dy),
        );
        return (e - c).distance * kr;
      }

      final cornerPts = cropped
          ? [
              OMrGeometry.markCenter(0),
              OMrGeometry.markCenter(1),
              OMrGeometry.markCenter(2),
              OMrGeometry.markCenter(3),
            ]
          : res.photoCorners.map((c) => c.point).toList();

      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      // Scale the full-resolution photo down to the canvas size. The
      // markers below are positioned in *device* pixels with the
      // work→display factors kx/ky, so the canvas must NOT be pre-scaled —
      // a canvas.scale(s) here stretched every marker by s away from
      // the top-left corner (a few percent on phone screenshots: small
      // near the top-left, clearly visible at the bottom-right — the
      // "slightly off" overlay look). drawImageRect scales the photo
      // without scaling the coordinate system.
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint()..filterQuality = FilterQuality.medium,
      );

      final ringPaint = ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 3.0;
      final fineRing = ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 2.5;
      final haze = ui.Paint();

      // Registration corners — the circle is sized to the corner mark
      // itself, so it sits concentric on the printed square. These points
      // are page pixels in cropped mode and work-image pixels otherwise,
      // so they take the display scale but never the homography.
      //
      // The mark is 13 pt on the page; a photographed sheet's 13 pt is
      // only res.scale × that on the work grid, so the ring has to shrink
      // with the page (the old markSize/2 × k drew it ~30 % oversized on
      // every phone photo).
      final markScale = cropped ? 1.0 : res.scale;
      final markR = OMrGeometry.markSize / 2 * markScale * kr + 2;
      ringPaint.color = const Color(0xB3000000);
      for (final c in cornerPts) {
        canvas.drawCircle(Offset(c.dx * kx, c.dy * ky), markR, ringPaint);
      }

      for (var i = 0; i < _total; i++) {
        final status = g.status[i];
        final a = i < res.answers.length ? res.answers[i] : -1;
        Color verdict;
        switch (status) {
          case 0:
            verdict = _ovCorrect;
          case 1:
            verdict = _ovWrong;
          case 3:
            verdict = _ovReview;
          default:
            verdict = _ovBlank;
        }
        // Borderline reads are drawn amber so the tutor checks them first.
        if (res.isFlagged(i)) verdict = _ovReview;
        ringPaint.color = verdict;
        // The column this question is printed in — its own measured
        // residual, exactly as the sampler used it.
        final colKey = OMrScanner.mcqPanelKey(i ~/ geo.perColumn);
        if (a >= 0) {
          // Filled disc at exactly the printed bubble's radius — an
          // oversized ring reads as sitting "off" the bubble, while a
          // concentric, same-size fill makes any misalignment visible
          // (and makes the verdict legible).
          final bp = geo.questionBubble(i + 1, a);
          final c2 = _mp(bp, panel: colKey);
          final bR = _mr(bp);
          canvas.drawCircle(
            c2,
            bR,
            ui.Paint()..color = verdict.withOpacity(.35),
          );
          canvas.drawCircle(c2, bR, ringPaint);
        } else {
          // blank / unread: draw a dim line across the row
          final p0 = _mp(geo.questionBubble(i + 1, 0), panel: colKey);
          final p3 = _mp(geo.questionBubble(i + 1, 3), panel: colKey);
          final dim = ui.Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..color = verdict.withOpacity(.65);
          canvas.drawLine(p0, p3, dim);
        }
        // The key marker for wrong/blank answers — a filled disc at
        // exactly the printed bubble's size, in its own green (the read
        // answer's disc carries the verdict colour, so the two stay
        // distinct).
        if (status == 1 || (status == 2 && g.key[i] >= 0)) {
          final bk = geo.questionBubble(i + 1, g.key[i]);
          final pc = _mp(bk, panel: colKey);
          final pR = _mr(bk);
          canvas.drawCircle(
            pc,
            pR,
            ui.Paint()..color = const Color(0x6612A150),
          );
          canvas.drawCircle(
            pc,
            pR,
            ui.Paint()
              ..style = ui.PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = const Color(0xCC12A150),
          );
        }
      }

      // ── identity panels (roll / registration / subject) + set code ──
      // Every digit the scanner actually read gets an indigo disc + ring on
      // the exact bubble it came from, so a printed "রোল ৪২১৭" can be traced
      // back to the sheet. A column that read '?' is *ambiguous*, not
      // blank — ringing a guess would claim a bubble was filled, so the
      // whole column gets a thin amber outline instead and the tutor looks
      // there first. Geometry comes from the same OMrGeometry the sheet was
      // printed with, so these are the printed columns.
      final panels = [
        (panel: 0, cols: 6, read: res.roll, key: OMrScanner.panelRoll),
        (
          panel: 1,
          cols: 10,
          read: res.registration,
          key: OMrScanner.panelRegistration,
        ),
        (
          panel: 2,
          cols: 3,
          read: res.subjectCode,
          key: OMrScanner.panelSubject,
        ),
      ];
      for (final p in panels) {
        for (var c = 0; c < p.cols; c++) {
          final ch = c < p.read.length ? p.read[c] : '?';
          final digit = int.tryParse(ch);
          if (digit != null) {
            final bp = geo.digitBubble(p.panel, c, digit);
            final bc = _mp(bp, panel: p.key);
            final bR = _mr(bp);
            haze.color = _ovIdentity.withOpacity(.32);
            canvas.drawCircle(bc, bR, haze);
            fineRing.color = _ovIdentity;
            canvas.drawCircle(bc, bR, fineRing);
          } else {
            // Ambiguous column: outline the whole digit stack, not one
            // bubble — nothing here is a read the tutor can trust.
            final top = geo.digitBubble(p.panel, c, 0);
            final bottom = geo.digitBubble(p.panel, c, 9);
            final half = OMrGeometry.bubbleRadiusPx + 4 * OMrGeometry.k;
            final yTop = top.dy - OMrGeometry.digitRowH / 2;
            final yBot = bottom.dy + OMrGeometry.digitRowH / 2;
            final quad = [
              _mp(Offset(top.dx - half, yTop), panel: p.key),
              _mp(Offset(top.dx + half, yTop), panel: p.key),
              _mp(Offset(top.dx + half, yBot), panel: p.key),
              _mp(Offset(top.dx - half, yBot), panel: p.key),
            ];
            fineRing.color = _ovReview;
            final box = Path()..addPolygon(quad, true);
            canvas.drawPath(box, fineRing);
          }
        }
      }

      // Set code (ক/খ/গ/ঘ) — teal, so it never reads as a graded verdict.
      if (res.setCode >= 0 && res.setCode <= 3) {
        final sp = geo.setBubble(res.setCode);
        final sc = _mp(sp, panel: OMrScanner.panelSet);
        final sR = _mr(sp);
        haze.color = _ovSet.withOpacity(.32);
        canvas.drawCircle(sc, sR, haze);
        fineRing.color = _ovSet;
        canvas.drawCircle(sc, sR, fineRing);
      }

      final picture = rec.endRecording();
      final out = await picture.toImage(w, h);
      final data = await out.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Colour key for the marked sheet, drawn directly under the overlay
  /// image so the indigo identity markers and the teal set marker are
  /// readable without a manual.
  Widget _overlayLegend() {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 14,
        runSpacing: 6,
        children: [
          _legendKey('Correct', _ovCorrect),
          _legendKey('Wrong', _ovWrong),
          _legendKey('Review', _ovReview),
          _legendKey('Roll/Reg/Subject', _ovIdentity),
          _legendKey('Set', _ovSet),
        ],
      ),
    );
  }

  Widget _legendKey(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 10.5, color: AppTheme.muted),
        ),
      ],
    );
  }

  Future<void> _printScorecard() async {
    if (!await _canUseScanner()) return;
    final res = _result;
    final g = _graded;
    if (res == null || g == null) return;
    try {
      await PaperPdf.printOmScorecard(
        title: _titleCtrl.text.trim().isEmpty
            ? (AppSettings.defaultName.isNotEmpty
                ? AppSettings.defaultName
                : 'OMR Test')
            : _titleCtrl.text.trim(),
        subject: _subjectCtrl.text.trim(),
        roll: res.roll,
        registration: res.registration,
        subjectCode: res.subjectCode,
        setCode: res.setCode >= 0 ? _letters[res.setCode] : '—',
        total: _total,
        score: g.score,
        correct: g.correct,
        wrong: g.wrong,
        blank: g.blank,
        ambiguous: g.ambiguous,
        answers: res.answers,
        key: _key,
      );
    } catch (e) {
      if (mounted) {
        await showProblemDialog(context, title: 'Print error', message: '$e');
      }
    }
  }

  Future<void> _saveKey() async {
    await OmrStore.saveKeyDraft(
      OmKeyDraft(
        paperTitle: _titleCtrl.text.trim(),
        total: _total,
        key: _key,
        savedAt: DateTime.now(),
      ),
    );
    if (!mounted) return; // the save can outlive the screen
    _snack('Answer key saved.');
  }

  void _scanNext() {
    setState(() {
      _step = 1;
      _saved = false;
      _scanHint = null;
      _activeRecordId = null;
      _photoBytes = null;
      _photoImage = null;
      _result = null;
      _graded = null;
      _overlayJpg = null;
    });
  }

  Future<void> _confirmReview() async {
    if (_busy || _result == null) return;
    if (!await _canUseScanner()) return;
    setState(() => _busy = true);
    try {
      final result = _result!;
      final graded = OMrScanner.grade(result, _key);
      final overlay = await _buildOverlay(result, graded);
      if (!mounted) return;
      final record = _recordOf(result, graded, id: _activeRecordId);
      await OmrStore.addRecord(record);
      if (!mounted) return;
      if (_batchMode) {
        final index = _batch.indexWhere((r) => r.id == record.id);
        if (index < 0) {
          _batch.add(record);
          _batchOverlays.add(overlay);
        } else {
          _batch[index] = record;
          _batchOverlays[index] = overlay;
        }
      }
      setState(() {
        _activeRecordId = record.id;
        _graded = graded;
        _overlayJpg = overlay;
        _step = 2;
        _saved = true;
      });
      await _loadHistory();
    } catch (e) {
      if (mounted) await _problem('Could not save this review', '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ═══════════════ camera-first batch sitting ═══════════════

  OmBatchSession _newSession() => OmBatchSession(
        id: OmBatchSession.newId(),
        startedAt: DateTime.now(),
        paperId: _paperId,
        paperTitle: _titleCtrl.text.trim(),
        subject: _subjectCtrl.text.trim(),
        setCode: _setCode,
        total: _total,
        key: List<int>.of(_key),
        records: const [],
        batchName: _roster?.batchName ?? '',
      );

  /// Opens the camera on the current paper and stays there until the
  /// teacher is done. Sheets arrive one at a time through [_liveFileSheet].
  Future<void> _startBatch() async {
    if (!await _canUseScanner()) return;
    if (_key.any((k) => k < 0)) {
      await _problem(
        'Answer key incomplete',
        'Complete the answer key first — or tap "Use saved paper".',
      );
      return;
    }
    if (!mounted) return;
    await OmrStore.saveLastScan(_lastScanConfig().toJson());
    _session ??= _newSession();
    _refreshPill();
    if (!mounted) return;
    setState(() => _batchMode = true);
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute(
        builder: (_) => OmLiveScanScreen(
          config: OmLiveScanConfig(
            pill: _pillText,
            batchMode: _autoBatch,
            onSheet: _liveFileSheet,
            onPickPaper: _showPaperPicker,
          ),
        ),
      ),
    );
    if (!mounted) return;
    var gallery = false;
    var edit = false;
    if (result is OmLiveResult) {
      gallery = result.gallery;
      edit = result.editKey;
    } else if (result is String) {
      gallery = result == 'gallery';
      edit = result == 'system';
    }
    if (edit) {
      setState(() => _batchMode = false);
      return;
    }
    if (gallery) await _importGalleryIntoSession();
    if (!mounted) return;
    final session = _session;
    if (session == null || session.records.isEmpty) {
      setState(() => _batchMode = false);
      return;
    }
    await _openBatchReview(session);
  }

  /// Scans one captured sheet, files it and hands it back to the camera for
  /// the toast. Returning null means "not readable" and the camera simply
  /// re-arms.
  Future<OmLiveSheet?> _liveFileSheet(Uint8List bytes) async {
    OmScanResult res;
    try {
      res = await compute(omrScanIsolateEntry, OmScanRequest(bytes, _total));
    } on OmDecodeException {
      res = await OMrScanner.scan(bytes, total: _total);
    }
    if (!res.ok) return null;

    // The sheet's own QR says which paper this is. A stack from a different
    // paper is worth a word, and the first sheet of a sitting may switch
    // the scanner over to it (question count included) before anything has
    // been filed under the old key.
    var note = <String>[];
    final qr = res.qr;
    if (qr != null) {
      final matches = qr.matchesPaper(
        paperId: _paperId,
        title: _titleCtrl.text.trim(),
        total: _total,
        setCode: _setCode,
      );
      if (!matches) {
        final paper = await _paperForQr(qr);
        final empty = _session?.records.isEmpty ?? true;
        if (paper != null && empty) {
          await _applyPaper(paper);
          note.add('Paper: ${paper.title}');
          if (qr.total != _total) {
            res = await _rescanWith(bytes, _total);
            if (!res.ok) return null;
          }
        } else if (paper != null) {
          note.add('Different paper: ${paper.title}');
        } else {
          note.add('Unrecognised paper · ${qr.total}Q');
        }
      }
    }

    final graded = OMrScanner.grade(res, _key);
    final overlay = await _buildOverlay(res, graded, photoBytes: bytes);
    final record = _recordOf(res, graded);
    await OmrStore.addRecord(record);
    _session = (_session ?? _newSession()).withRecord(record);
    await OmrStore.saveSession(_session!.toJson());
    _liveResults[record.id] = res;
    _livePhotos[record.id] = bytes;
    if (overlay != null) _liveOverlays[record.id] = overlay;
    if (mounted) setState(() => _history = [record, ..._history]);
    final flagged = OmSheetFlags.needsReview(
      record,
      prefill: AppSettings.omrPrefill,
    );
    if (flagged && note.isEmpty) {
      final labels = OmSheetFlags.panelLabels(
        record,
        prefill: AppSettings.omrPrefill,
      );
      note.add(
        labels.isEmpty
            ? '${record.reviewIndices.length} question(s) to check'
            : labels.join(' · '),
      );
    }
    return OmLiveSheet(
      record: record,
      overlay: overlay,
      note: note.isEmpty ? null : note.join(' · '),
      needsReview: flagged,
      studentName: _roster?.nameFor(record.roll),
    );
  }

  Future<OmScanResult> _rescanWith(Uint8List bytes, int total) async {
    try {
      return await compute(omrScanIsolateEntry, OmScanRequest(bytes, total));
    } on OmDecodeException {
      return OMrScanner.scan(bytes, total: total);
    }
  }

  /// The saved paper a decoded QR belongs to, if this device has it.
  Future<SavedPaper?> _paperForQr(OmQrPayload qr) async {
    final id = qr.paperId;
    if (id != null) {
      final direct = await PaperLibrary.savedPaper(id);
      if (direct != null && direct.key.isNotEmpty) return direct;
    }
    final papers = await PaperLibrary.loadSavedPapers();
    for (final paper in papers) {
      if (paper.key.isEmpty) continue;
      if (qr.matchesPaper(
        paperId: paper.id,
        title: paper.title,
        total: paper.total,
        setCode: paper.setCode,
      )) {
        return paper;
      }
    }
    return null;
  }

  Future<void> _applyPaper(SavedPaper paper) async {
    if (!mounted) return;
    setState(() {
      _paperId = paper.id;
      _titleCtrl.text = paper.title;
      _subjectCtrl.text = paper.subject;
      _setCode = paper.setCode;
      _total = paper.total;
      _key = paper.key.length == paper.total
          ? List<int>.of(paper.key)
          : List<int>.filled(paper.total, -1);
      _step = 1;
    });
    _refreshPill();
    await OmrStore.saveLastScan(_lastScanConfig().toJson());
  }

  /// A sitting is one paper: switching paper or key mid-run would mix class
  /// averages from two answer keys. The sheets already scanned are saved in
  /// history either way, so the only thing at stake is the summary — but the
  /// summary is the point, so ask first.
  Future<bool> _clearSittingFor(bool changed, String title) async {
    final pending = _session?.records.length ?? 0;
    if (!changed || pending == 0) return true;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Start a new sitting?'),
        content: Text(
          'The ${pending == 1 ? 'sheet' : '$pending sheets'} already scanned '
          '${pending == 1 ? 'stays' : 'stay'} in history, but the class '
          'summary starts empty for '
          '${title.isEmpty ? 'this paper' : title}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Keep scanning'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('New sitting'),
          ),
        ],
      ),
    );
    if (go != true) return false;
    _session = null;
    _liveResults.clear();
    _livePhotos.clear();
    _liveOverlays.clear();
    return true;
  }

  /// The lightweight paper switcher behind the pill: saved papers, the last
  /// key draft, or the way out to the full setup screen.
  Future<void> _showPaperPicker(BuildContext context) async {
    final papers = await PaperLibrary.loadSavedPapers();
    final draft = await OmrStore.loadKeyDraft();
    if (!context.mounted) return;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          children: [
            const Text(
              'Switch paper',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Every sheet is graded with the key of the paper you pick.',
              style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
            ),
            const SizedBox(height: 8),
            if (papers.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  'No saved papers with an answer key yet.',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
            for (final paper in papers)
              if (paper.key.isNotEmpty)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: _paperId == paper.id
                      ? const AppIcon(
                          PhosphorIcons.checkCircle,
                          color: AppTheme.success,
                          size: 20,
                        )
                      : const AppIcon(PhosphorIcons.fileText, size: 20),
                  title: Text(
                    paper.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    '${paper.total}Q · ${paper.subject}'
                    '${paper.setCode.isEmpty ? '' : ' · Set ${paper.setCode}'}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onTap: () => Navigator.of(c).pop(paper),
                ),
            if (draft != null && draft.key.any((k) => k >= 0)) ...[
              const Divider(height: 18),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const AppIcon(PhosphorIcons.clockCounterClockwise),
                title: Text(
                  draft.paperTitle.trim().isEmpty
                      ? 'Last key draft'
                      : draft.paperTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  '${draft.total} questions',
                  style: const TextStyle(fontSize: 11.5),
                ),
                onTap: () => Navigator.of(c).pop(draft),
              ),
            ],
            const Divider(height: 18),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const AppDuotoneIcon(
                PhosphorIcons.usersThreeDuotone,
              ),
              title: Text(
                _roster == null
                    ? 'Link class roster…'
                    : 'Roster · ${_roster!.batchName}',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                _roster == null
                    ? 'Show names and absentees'
                    : '${_roster!.length} students · names and absentees',
                style: const TextStyle(fontSize: 11.5),
              ),
              onTap: () => Navigator.of(c).pop('roster'),
            ),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const AppIcon(PhosphorIcons.pencilSimple),
              title: const Text(
                'Answer key & papers…',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Leave the camera and edit the key',
                style: TextStyle(fontSize: 11.5),
              ),
              onTap: () => Navigator.of(c).pop('edit'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice is SavedPaper) {
      if (!await _clearSittingFor(choice.id != _paperId, choice.title)) return;
      await _applyPaper(choice);
    } else if (choice is OmKeyDraft) {
      // Same draft re-picked: nothing changes, so nothing to ask.
      var differs = choice.total != _total;
      for (var i = 0; !differs && i < choice.total; i++) {
        if (i >= _key.length || _key[i] != choice.key[i]) differs = true;
      }
      if (!await _clearSittingFor(differs, choice.paperTitle.trim())) return;
      setState(() {
        _total = choice.total;
        _key = List<int>.filled(choice.total, -1);
        for (var i = 0; i < choice.total && i < choice.key.length; i++) {
          _key[i] = choice.key[i];
        }
        if (choice.paperTitle.trim().isNotEmpty) {
          _titleCtrl.text = choice.paperTitle;
        }
        _paperId = '';
        _setCode = '';
      });
      _refreshPill();
    } else if (choice == 'roster') {
      await _editRoster();
    } else if (choice == 'edit') {
      if (!mounted) return;
      setState(() {
        _batchMode = false;
        _step = 0;
      });
      Navigator.of(this.context).pop(const OmLiveResult(editKey: true));
    }
  }

  /// Gallery import while the batch is running: the same scan-and-file path
  /// as the camera, without the per-sheet review dialog.
  Future<void> _importGalleryIntoSession() async {
    final picked = await ImagePicker().pickMultiImage(
      imageQuality: 90,
      maxWidth: 4096,
    );
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _busy = true;
      _batchProgress = 'Reading 0/${picked.length}…';
    });
    var done = 0;
    for (final file in picked) {
      if (!mounted) return;
      setState(() => _batchProgress = 'Reading ${done + 1}/${picked.length}…');
      try {
        final sheet = await _liveFileSheet(await file.readAsBytes());
        if (sheet != null) done++;
      } catch (_) {
        // One unreadable photo must not stop the import.
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _batchProgress = null;
    });
    final session = _session;
    if (session != null && session.records.isNotEmpty) {
      await _openBatchReview(session);
    }
  }

  /// Done: the class list, with the flagged sheets first in the queue.
  Future<void> _openBatchReview(OmBatchSession session) async {
    final updated = await Navigator.of(context).push<List<OmScanRecord>>(
      MaterialPageRoute(
        builder: (_) => OmBatchReviewScreen(
          session: session,
          overlays: Map<String, Uint8List>.of(_liveOverlays),
          roster: _roster,
          onFix: _fixFromReview,
          onRosterLinked: _linkRoster,
          onAnalytics: _openAnalytics,
          onShare: (records) => _shareClassList(records),
        ),
      ),
    );
    if (!mounted || updated == null) return;
    // The roster link may have changed while the summary was open.
    final linked = _session?.batchName ?? session.batchName;
    var merged = session.withBatchName(linked);
    for (final record in updated) {
      merged = merged.withRecord(record);
    }
    _session = merged;
    await OmrStore.saveSession(merged.toJson());
    // Archive it too: the active session slot holds the stack being scanned,
    // this is what Exam history lists.
    await OmrStore.saveExam(merged.toJson());
    if (mounted) await _loadHistory();
  }

  /// Re-opens one flagged sheet in the tap-to-correct editor and files the
  /// correction. Clean sheets are never opened this way.
  ///
  /// The review screen shows "n of m unclear" and walks the queue: tapping
  /// Next Unclear opens the following flagged sheet without coming back to
  /// the class list first. The callback still returns once, with the last
  /// sheet that was filed.
  Future<OmScanRecord?> _fixFromReview(OmScanRecord record) async {
    final queue = _unclearQueue();
    var at = queue.indexWhere((r) => r.id == record.id);
    var current = record;
    OmScanRecord? filed;

    while (true) {
      if (!mounted) return filed;
      final result = _liveResults[current.id];
      if (result == null) return filed;
      final outcome = await reviewOmrSheet(
        context,
        result,
        annotatedJpeg: _liveOverlays[current.id],
        title: _roster == null
            ? 'Roll ${omRollText(current.roll)}'
            : _roster!.labelFor(current.roll),
        subtitle: _examSubtitle(),
        // A sheet opened outside the queue (a clean one, or one whose live
        // read is gone) gets no counter and a plain Done.
        unclearIndex: at < 0 ? 0 : at + 1,
        unclearTotal: at < 0 ? 0 : queue.length,
      );
      if (outcome == null || !mounted) return filed;
      filed = await _fileCorrection(current, outcome.result);
      if (outcome.action == OmReviewAction.done) return filed;
      if (at < 0 || at + 1 >= queue.length) return filed;
      at++;
      current = queue[at];
    }
  }

  /// The flagged sheets of the sitting, in class-list order: the queue the
  /// review screen counts through.
  List<OmScanRecord> _unclearQueue() {
    final session = _session;
    if (session == null) return const [];
    return [
      for (final r in session.records)
        if (OmSheetFlags.needsReview(r, prefill: AppSettings.omrPrefill)) r,
    ];
  }

  /// Exam line under the student's name in the review header.
  String _examSubtitle() {
    final session = _session;
    if (session == null) return 'OMR sheet review';
    final title =
        session.paperTitle.isEmpty ? 'OMR sheet review' : session.paperTitle;
    return session.batchName.isEmpty ? title : '$title · ${session.batchName}';
  }

  /// Grades a corrected read, redraws its overlay and files it over the
  /// original record in history and in the sitting.
  Future<OmScanRecord?> _fileCorrection(
    OmScanRecord record,
    OmScanResult fixed,
  ) async {
    final graded =
        OMrScanner.grade(fixed, record.key.isEmpty ? _key : record.key);
    final overlay = await _buildOverlay(
      fixed,
      graded,
      photoBytes: _livePhotos[record.id],
    );
    _liveResults[record.id] = fixed;
    if (overlay != null) _liveOverlays[record.id] = overlay;
    final corrected = correctRecord(
      record,
      fixed,
      graded,
      prefill: AppSettings.omrPrefill,
    );
    await OmrStore.addRecord(corrected);
    final session = _session;
    if (session != null) {
      _session = session.withRecord(corrected);
      await OmrStore.saveSession(_session!.toJson());
    }
    if (mounted) await _loadHistory();
    return corrected;
  }

  Future<void> _openAnalytics() async {
    if (!await SubscriptionGuard.require(
      context,
      PremiumFeature.omrScanner,
    )) {
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const OMrAnalyticsScreen()),
    );
  }

  /// Export / share: the class list as a one-page PDF, through the same
  /// print stack the scorecard uses (so Windows and Android both work).
  Future<void> _shareClassList(List<OmScanRecord> records) async {
    try {
      final roster = _roster;
      final names = <String, String>{};
      if (roster != null) {
        for (final record in records) {
          final name = roster.nameFor(record.roll);
          final key = omRollKey(record.roll);
          if (name != null && key.isNotEmpty) names[key] = name;
        }
      }
      await PaperPdf.shareOmrClassList(
        title: _titleCtrl.text.trim().isEmpty
            ? (AppSettings.defaultName.isNotEmpty
                ? AppSettings.defaultName
                : 'OMR Test')
            : _titleCtrl.text.trim(),
        subject: _subjectCtrl.text.trim(),
        setCode: _setCode,
        total: _total,
        records: records,
        prefill: AppSettings.omrPrefill,
        names: names.isEmpty ? null : names,
      );
    } catch (e) {
      if (mounted) {
        await showProblemDialog(context, title: 'Export error', message: '$e');
      }
    }
  }

  // ═══════════════════ UI ═══════════════════

  @override
  Widget build(BuildContext context) {
    if (!_accessChecked) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final result = _result;
    final graded = _graded;
    return Scaffold(
      appBar: AppBar(
        title: const Text('OMR Scanner'),
        actions: [
          IconButton(
            tooltip: 'Analytics & leaderboard',
            onPressed: () async {
              if (!await SubscriptionGuard.require(
                context,
                PremiumFeature.omrScanner,
              )) return;
              if (!context.mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const OMrAnalyticsScreen()),
              );
            },
            icon: const AppDuotoneIcon(PhosphorIcons.chartBarDuotone),
          ),
          IconButton(
            tooltip: 'Key draft restore',
            onPressed: _busy || _step != 0 ? null : _restoreKeyDraft,
            icon: const AppDuotoneIcon(
              PhosphorIcons.clockCounterClockwiseDuotone,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 30),
          children: [
            WorkflowProgress(
              steps: const ['Paper & key', 'Scan', 'Review & print'],
              current: _step,
            ),
            if (_step > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _busy ? null : () => setState(() => _step--),
                  icon: const AppDuotoneIcon(
                    PhosphorIcons.arrowLeftDuotone,
                    size: 16,
                  ),
                  label: const Text('Back'),
                ),
              ),
            if (_step == 0) ...[
              GlassCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Paper & answer key',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          '$_keyDone/$_total filled',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _keyDone == _total
                                ? AppTheme.success
                                : AppTheme.warning,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final title = TextField(
                          controller: _titleCtrl,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Paper title',
                            isDense: true,
                          ),
                        );
                        final subject = TextField(
                          controller: _subjectCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Subject (optional)',
                            isDense: true,
                          ),
                        );
                        // Two half-width fields clip a paper title on a 320 dp
                        // phone; stack them whenever the row would be tight.
                        if (constraints.maxWidth < 360) {
                          return Column(
                            children: [
                              title,
                              const SizedBox(height: 10),
                              subject,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: title),
                            const SizedBox(width: 10),
                            Expanded(child: subject),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: TdGhostButton(
                        label: 'Use saved paper',
                        icon: PhosphorIconsRegular.files,
                        onPressed: _busy ? null : _pickSavedPaper,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Text(
                          'মোট প্রশ্ন',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 12),
                        IconButton(
                          onPressed:
                              _total > 5 ? () => _setTotal(_total - 5) : null,
                          icon: const AppDuotoneIcon(
                            PhosphorIcons.minusCircleDuotone,
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          child: Center(
                            child: Text(
                              '$_total',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed:
                              _total < 100 ? () => _setTotal(_total + 5) : null,
                          icon: const AppDuotoneIcon(
                            PhosphorIcons.plusCircleDuotone,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: _key.any((k) => k >= 0) ? _clearKey : null,
                          child: const Text('Clear all'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _keyGrid(),
                  ],
                ),
              ),
              FilledButton(
                onPressed: _busy || _keyDone != _total
                    ? null
                    : () => setState(() => _step = 1),
                child: const Text('Continue to scan'),
              ),
            ],
            if (_step == 1) ...[
              GlassCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Scan the OMR sheet',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    const Text(
                      'Keep the whole sheet in frame with all four corner marks visible, in even light.',
                      style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                    ),
                    if (_scanHint != null) ...[
                      const SizedBox(height: 10),
                      _retakeHint(),
                    ],
                    const SizedBox(height: 10),
                    if (_photoBytes == null)
                      Row(
                        children: [
                          Expanded(
                            child: AppButton(
                              label: 'Camera',
                              icon: PhosphorIcons.cameraDuotone,
                              onPressed: _busy ? null : _openCamera,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: AppButton(
                              label: 'Gallery',
                              icon: PhosphorIcons.imagesDuotone,
                              outlined: true,
                              onPressed: _busy
                                  ? null
                                  : () => _pickPhoto(ImageSource.gallery),
                            ),
                          ),
                        ],
                      )
                    else
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(_photoBytes!, fit: BoxFit.fitWidth),
                      ),
                    if (_step == 1 && _photoBytes != null) ...[
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () => _scanNext(),
                        icon: const AppDuotoneIcon(
                          PhosphorIcons.xDuotone,
                          size: 16,
                        ),
                        label: const Text('Change / remove photo'),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy ? null : _batchDialog,
                            icon: const AppDuotoneIcon(
                              PhosphorIcons.usersThreeDuotone,
                              size: 18,
                            ),
                            label: const Text('Batch scan'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy ? null : _openExamHistory,
                            icon: const AppIcon(
                              PhosphorIcons.clockCounterClockwise,
                              size: 17,
                            ),
                            label: const Text('Exams'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_step == 1 && _photoBytes != null) ...[
              const SizedBox(height: 12),
              AppButton(
                label: 'Read sheet & review',
                icon: PhosphorIcons.qrCodeDuotone,
                onPressed: _busy ? null : _scan,
              ),
            ],
            // ── Review & print: tap-to-correct review, then the score card ──
            if (_step == 2 && result != null) ...[
              if (_photoBytes != null)
                SizedBox(
                  height: 280,
                  child: InteractiveViewer(
                    maxScale: 5,
                    child: Image.memory(_photoBytes!, fit: BoxFit.contain),
                  ),
                ),
              AbsorbPointer(
                absorbing: _busy,
                child: OmrAnswerReview(
                  result: result,
                  onChanged: (r) => setState(() {
                    _result = r;
                    _graded = OMrScanner.grade(r, _key);
                    // A corrected reading is a new review: the score card
                    // stays hidden until it is saved again.
                    _saved = false;
                  }),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : _confirmReview,
                child: Text(
                  _saved
                      ? 'Save review changes'
                      : 'Confirm answers, grade & save',
                ),
              ),
            ],
            if (_batchMode) ...[
              const SizedBox(height: 12),
              GlassCard(
                padding: const EdgeInsets.all(14),
                highlighted: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const AppDuotoneIcon(
                          PhosphorIcons.usersThreeDuotone,
                          color: AppColors.emerald,
                          secondaryColor: AppColors.mint,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Batch scan on — ${_batch.length} sheet(s) graded. Scan the next student, then finish.',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: AppButton(
                            label: 'Cancel batch',
                            icon: PhosphorIcons.xDuotone,
                            outlined: true,
                            onPressed: _cancelBatch,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: AppButton(
                            label: 'Finish batch',
                            icon: PhosphorIcons.flagDuotone,
                            onPressed: _batch.isEmpty ? null : _finishBatch,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (_busy)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Row(
                  children: [
                    const ActivityIndicator(color: AppColors.emerald),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(_batchProgress ?? 'শিট পড়া হচ্ছে...'),
                    ),
                  ],
                ),
              ),
            if (_step == 2 && _saved && result != null && graded != null) ...[
              const SizedBox(height: 14),
              GlassCard(
                padding: const EdgeInsets.all(16),
                highlighted: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${graded.score} / ${graded.total}   (${graded.percent.toStringAsFixed(1)}%)',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        color: AppColors.emerald,
                      ),
                    ),
                    if ((_scanMs ?? 0) > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'Scanned in ${(_scanMs! / 1000).toStringAsFixed(1)}s',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.muted,
                          ),
                        ),
                      ),
                    if (graded.ambiguous > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Double-marked questions are invalid and count as wrong.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.warning,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _chip('সঠিক ${graded.correct}', AppTheme.success),
                        _chip('ভুল ${graded.wrong}', AppTheme.danger),
                        _chip('খালি ${graded.blank}', AppTheme.muted),
                        if (graded.ambiguous > 0)
                          _chip(
                            'দ্বি-দাগ ${graded.ambiguous}',
                            AppTheme.warning,
                          ),
                        _chip('রোল ${result.roll}', AppColors.emerald),
                        _chip(
                          'রেজিস্ট্রেশন ${result.registration}',
                          result.registration.contains('?')
                              ? AppTheme.warning
                              : AppColors.emerald,
                        ),
                        // Prefill off in Settings → sheet codes are not used.
                        if (AppSettings.omrPrefill) ...[
                          _chip(
                            'বিষয় কোড ${result.subjectCode}',
                            AppColors.emerald,
                          ),
                          _chip(
                            'সেট ${result.setCode >= 0 ? _letters[result.setCode] : '—'}',
                            AppColors.emerald,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (result.registration.contains('?'))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Registration no. unclear: ${result.registration}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.warning,
                          ),
                        ),
                      ),
                    if (_overlayJpg != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(_overlayJpg!, fit: BoxFit.fitWidth),
                      ),
                      _overlayLegend(),
                    ],
                    if (_layoutHint != null) ...[
                      const SizedBox(height: 10),
                      TdAmberBanner(
                        text: 'Reads like a ${_layoutHint}Q sheet ('
                            '${omrColumnsFor(_layoutHint!)} columns) — '
                            'Rescan at ${_layoutHint}Q',
                        showChevron: true,
                        onTap: () => _rescanAt(_layoutHint!),
                      ),
                    ],
                    const SizedBox(height: 12),
                    _verdictGrid(graded),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: AppButton(
                            label: 'Print PDF',
                            icon: PhosphorIcons.printerDuotone,
                            onPressed: _printScorecard,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: AppButton(
                            label: 'Save key',
                            icon: PhosphorIcons.floppyDiskDuotone,
                            outlined: true,
                            onPressed: _saveKey,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _scanNext,
                        icon: const AppDuotoneIcon(
                          PhosphorIcons.userDuotone,
                          size: 18,
                        ),
                        label: const Text("Scan next student's OMR sheet"),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            // ── batch results ──
            if (_batchDone != null && _batchDone!.isNotEmpty) ...[
              const SizedBox(height: 14),
              GlassCard(
                padding: const EdgeInsets.all(16),
                highlighted: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Batch results',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _closeBatchResults,
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_batchDoneOverlays.isNotEmpty) ...[
                      _batchSheetPager(),
                      const SizedBox(height: 12),
                    ],
                    _batchSummary(),
                    const SizedBox(height: 10),
                    for (var i = 0; i < _batchDone!.length; i++)
                      _batchRow(i, _batchDone![i]),
                    const SizedBox(height: 8),
                    const Text(
                      'Every result is also saved in the scan history below.',
                      style: TextStyle(fontSize: 11, color: AppTheme.muted),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            // History
            if (_history.isNotEmpty) ...[
              Row(
                children: [
                  const Text(
                    'স্ক্যান হিস্টরি',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () async {
                      for (final r in _history) {
                        await OmrStore.deleteRecord(r.id);
                      }
                      await _loadHistory();
                    },
                    child: const Text('Clear all'),
                  ),
                ],
              ),
              for (final r in _history)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor:
                            r.score * 100 ~/ math.max(1, r.total) >= 50
                                ? AppTheme.success
                                : AppTheme.warning,
                        child: Text(
                          '${r.score}/${r.total}',
                          style: const TextStyle(
                            fontSize: 9,
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.roll.isEmpty ? 'রোল —' : 'রোল ${r.roll}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${r.paperTitle.isEmpty ? '—' : r.paperTitle} • সেট ${r.setCode} • ${_dateStr(r.date)}',
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: AppTheme.muted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => _showRecord(r),
                        icon: const AppDuotoneIcon(
                          PhosphorIcons.eyeDuotone,
                          size: 18,
                          color: AppColors.emerald,
                          secondaryColor: AppColors.mint,
                        ),
                      ),
                      IconButton(
                        onPressed: () async {
                          await OmrStore.deleteRecord(r.id);
                          await _loadHistory();
                        },
                        icon: const AppDuotoneIcon(
                          PhosphorIcons.trashDuotone,
                          size: 18,
                          color: AppTheme.danger,
                          secondaryColor: AppColors.light,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  String _dateStr(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  /// Amber retake prompt for the Scan step. The failure dialog is
  /// dismissible, so the reason for the failed read stays on screen next to a
  /// one-tap retake.
  Widget _retakeHint() => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.warning.withOpacity(.10),
          border: Border.all(color: AppTheme.warning.withOpacity(.45)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AppDuotoneIcon(
              PhosphorIcons.warningCircle,
              color: AppTheme.warning,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _scanHint!,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'Retake the photo with the whole sheet in frame, all four '
                    'corner marks visible, in even light.',
                    style: TextStyle(fontSize: 11, color: AppTheme.muted),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _busy ? null : _openCamera,
                      icon: const AppDuotoneIcon(
                        PhosphorIcons.cameraDuotone,
                        size: 16,
                      ),
                      label: const Text('Retake photo'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _chip(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: color.withOpacity(.12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withOpacity(.5)),
        ),
        child: Text(
          label,
          style: TextStyle(
              fontSize: 11, fontWeight: FontWeight.w700, color: color),
        ),
      );

  // ── batch results helpers ──

  double _pct(OmScanRecord r) => r.score * 100.0 / math.max(1, r.total);

  /// Swipeable pager over every graded sheet of the batch (swipe
  /// right-to-left, or left-to-right). Each page = the sheet's result
  /// overlay with a roll/score caption.
  Widget _batchSheetPager() {
    final n = _batchDoneOverlays.length;
    return Column(
      children: [
        SizedBox(
          height: 460,
          child: PageView.builder(
            itemCount: n,
            itemBuilder: (c, i) {
              final rec = _batchDone![i];
              final overlay = _batchDoneOverlays[i];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: overlay == null
                            ? const Center(
                                child: Text(
                                  'শিটের ছবি পাওয়া যায়নি — ফল নিচের সারিতে',
                                  style: TextStyle(color: AppTheme.muted),
                                ),
                              )
                            : Image.memory(overlay, fit: BoxFit.contain),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${i + 1}/$n • '
                      '${rec.roll.isEmpty ? 'রোল —' : 'রোল ${rec.roll}'} • '
                      '${rec.score}/${rec.total} • '
                      '${rec.correct} সঠিক • ${rec.wrong} ভুল',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.muted,
                      ),
                    ),
                    _overlayLegend(),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          '⟵  স্লাইড করে পরের শিট দেখুন  ⟶',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: AppTheme.muted),
        ),
      ],
    );
  }

  Widget _batchSummary() {
    final items = _batchDone!;
    final n = items.length;
    final avg = items.fold<double>(0, (s, r) => s + _pct(r)) / n;
    var best = items.first;
    var low = items.first;
    for (final r in items) {
      if (_pct(r) > _pct(best)) best = r;
      if (_pct(r) < _pct(low)) low = r;
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _chip('Sheets $n', AppColors.emerald),
        _chip('Avg ${avg.toStringAsFixed(1)}%', AppColors.emerald),
        _chip('Best ${best.score}/${best.total}', AppTheme.success),
        _chip('Lowest ${low.score}/${low.total}', AppTheme.warning),
      ],
    );
  }

  Widget _batchRow(int i, OmScanRecord r) {
    final pass = _pct(r) >= 50;
    return InkWell(
      onTap: () => _showRecord(r),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              child: Text(
                '${i + 1}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.muted,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                r.roll.isEmpty ? 'Roll —' : 'Roll ${r.roll}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${r.correct}✓',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppTheme.success,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${r.wrong}✗',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppTheme.danger,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${r.blank}·',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppTheme.muted,
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: (pass ? AppTheme.success : AppTheme.warning).withOpacity(
                  .14,
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: pass ? AppTheme.success : AppTheme.warning,
                ),
              ),
              child: Text(
                '${r.score}/${r.total}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _keyGrid() {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisExtent: 58,
        crossAxisSpacing: 10,
        mainAxisSpacing: 6,
      ),
      itemCount: _total,
      itemBuilder: (context, i) {
        final chosen = _key[i];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: chosen >= 0 ? AppColors.mint : AppColors.surfaceAlt,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: chosen >= 0 ? AppColors.mintBorder : AppColors.hairline,
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 26,
                child: Text(
                  '${i + 1}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.muted,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              for (var o = 0; o < 4; o++)
                Expanded(
                  child: GestureDetector(
                    onTap: _busy
                        ? null
                        : () => setState(() {
                              _key[i] = o;
                              _result = null;
                              _graded = null;
                              _activeRecordId = null;
                              _saved = false;
                            }),
                    child: Center(
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: chosen == o
                              ? AppColors.emerald
                              : AppColors.surface,
                          border: Border.all(
                            color: chosen == o
                                ? AppColors.emerald
                                : AppColors.hairline,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            _letters[o],
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: chosen == o
                                  ? AppColors.onColor
                                  : AppColors.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  void _clearKey() {
    setState(() => _key = List<int>.filled(_total, -1));
  }

  // ── saved-paper link (no manual key entry) ──────────────────────

  /// Opens the list of papers saved from the in-app builder and loads the
  /// chosen one's title, subject, total and full answer key.
  Future<void> _pickSavedPaper() async {
    final papers = await PaperLibrary.loadSavedPapers();
    if (papers.isEmpty) {
      await _problem(
        'No saved papers',
        'No saved papers yet. Generate a paper and tap "Save paper".',
      );
      return;
    }
    if (!mounted) return;
    final p = await showDialog<SavedPaper>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Use a saved paper'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (final sp in papers)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      sp.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${sp.subject} • ${sp.total} questions'
                      '${sp.setCode != '—' ? ' • set ${sp.setCode}' : ''}',
                    ),
                    onTap: () => Navigator.pop(c, sp),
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
        ],
      ),
    );
    if (p == null) return;
    if (!mounted) return; // loading + dialog can outlive the screen
    setState(() {
      _total = p.total;
      _key = List<int>.of(p.key);
      _titleCtrl.text = p.title;
      _subjectCtrl.text = p.subject;
      _result = null;
      _graded = null;
      _overlayJpg = null;
    });
    _snack('Answer key loaded — ${p.total} questions, ready to scan.');
  }

  // ── batch (whole-class) scan ────────────────────────────────────

  /// Entry point for batch scanning: pick the source for the whole class.
  Future<void> _batchDialog() async {
    if (!await _canUseScanner()) return;
    if (_key.any((k) => k < 0)) {
      await _problem(
        'Answer key incomplete',
        'Complete the answer key first — or tap "Use saved paper".',
      );
      return;
    }
    if (!mounted) return;
    final mode = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Batch scan'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Every sheet is graded with the current answer key and saved to the scan history.',
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              icon: const AppDuotoneIcon(
                PhosphorIcons.imagesDuotone,
                color: AppColors.onColor,
                secondaryColor: AppColors.light,
                size: 18,
              ),
              label: const Text('Gallery (pick many)'),
              onPressed: () => Navigator.pop(c, 'gallery'),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              icon: const AppDuotoneIcon(
                PhosphorIcons.cameraDuotone,
                color: AppColors.onColor,
                secondaryColor: AppColors.light,
                size: 18,
              ),
              label: const Text('Camera (one by one)'),
              onPressed: () => Navigator.pop(c, 'camera'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (mode == 'gallery') {
      await _runBatchGallery();
    } else if (mode == 'camera') {
      await _startBatch();
    }
  }

  /// Gallery batch: pick many photos at once, scan + grade each in order.
  Future<void> _runBatchGallery() async {
    final picked = await ImagePicker().pickMultiImage(
      imageQuality: 90,
      maxWidth: 4096,
    );
    if (picked.isEmpty || !mounted) return;
    final items = <OmScanRecord>[];
    final overlays = <Uint8List?>[];
    setState(() {
      _busy = true;
      _batchProgress = 'Scanning 0/${picked.length}…';
    });
    var idx = 0;
    for (final f in picked) {
      idx++;
      if (!mounted) return;
      setState(() => _batchProgress = 'Scanning $idx/${picked.length}…');
      try {
        final bytes = await f.readAsBytes();
        OmScanResult res;
        try {
          res = await compute(
            omrScanIsolateEntry,
            OmScanRequest(bytes, _total),
          );
        } on OmDecodeException {
          // Background isolate can't decode it — retry on the UI isolate.
          res = await OMrScanner.scan(bytes, total: _total);
        }
        if (!res.ok) continue; // unreadable sheet — skip, keep going
        if (!mounted) return;
        // Draw the marked sheet first, so the review screen can show the
        // teacher the same overlay the verdict was drawn on.
        var graded = OMrScanner.grade(res, _key);
        var overlay = await _buildOverlay(res, graded, photoBytes: bytes);
        if (!mounted) return;
        final reviewed = await reviewOmrSheet(
          context,
          res,
          annotatedJpeg: overlay,
          title: 'Review sheet $idx of ${picked.length}',
          subtitle: _examSubtitle(),
        );
        if (reviewed == null) continue;
        if (!mounted) return;
        if (!identical(reviewed.result, res)) {
          // The teacher corrected a reading: the markers must follow it.
          res = reviewed.result;
          graded = OMrScanner.grade(res, _key);
          overlay = await _buildOverlay(res, graded, photoBytes: bytes);
        }
        final rec = _recordOf(res, graded);
        items.add(rec);
        overlays.add(overlay);
        await OmrStore.addRecord(rec);
      } catch (_) {
        // Skip this sheet and continue the batch.
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _batchProgress = null;
      _step = 2;
      _batchDone = items;
      _batchDoneOverlays = overlays;
      _batchMode = false;
    });
    await _loadHistory();
    if (items.isEmpty && mounted) {
      await showProblemDialog(
        context,
        title: 'No sheet could be read',
        message: 'None of the selected photos could be aligned to the OMR '
            'grid.',
        detail:
            'Check that each sheet is flat, fills the frame with a small margin, and the bubbles are clearly filled — then try again.',
      );
    }
  }

  void _finishBatch() {
    setState(() {
      _batchDone = _batch;
      _batchDoneOverlays = _batchOverlays;
      _batchMode = false;
      _batch = [];
      _batchOverlays = [];
    });
  }

  void _cancelBatch() {
    setState(() {
      _batchMode = false;
      _batch = [];
    });
  }

  void _closeBatchResults() {
    setState(() {
      _batchDone = null;
      _batchDoneOverlays = const [];
    });
  }

  Widget _verdictGrid(OmGraded g) {
    // Ten questions per column, swipe across: a 100-question paper used to be
    // five screens of wrapping text.
    const perColumn = 10;
    final columns = <List<int>>[
      for (var i = 0; i < g.total; i += perColumn)
        [
          for (var j = i; j < i + perColumn && j < g.total; j++) j,
        ],
    ];
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Text(
                'প্রশ্নভিত্তিক ফল',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              if (columns.length > 1)
                const Text(
                  'swipe ›',
                  style: TextStyle(fontSize: 10.6, color: AppColors.muted),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            key: const Key('omr-verdict-hgrid'),
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var c = 0; c < columns.length; c++) ...[
                  if (c > 0) const SizedBox(width: 18),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final i in columns[c])
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            '${i + 1}.${_choiceLetter(i, g)}'
                            '${_glyph(g.status[i])}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: g.isFlagged(i)
                                  ? AppColors.amberCtaDeep
                                  : g.status[i] == 0
                                      ? AppTheme.success
                                      : (g.status[i] == 1
                                          ? AppTheme.danger
                                          : AppColors.muted),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (g.needsReview.any((r) => r)) ...[
            const SizedBox(height: 8),
            Text(
              'Amber: borderline mark. Check it before you trust the score.',
              style: TextStyle(
                fontSize: 11.5,
                color: AppTheme.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _choiceLetter(int i, OmGraded g) =>
      i < g.answers.length && g.answers[i] >= 0
          ? _letters[g.answers[i]]
          : (i < g.answers.length && g.answers[i] == -2 ? '?' : '—');

  String _glyph(int status) =>
      status == 0 ? '✓' : (status == 1 ? '✗' : (status == 2 ? '·' : '?'));

  Future<void> _showRecord(OmScanRecord r) async {
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          'রোল ${r.roll.isEmpty ? '—' : r.roll} • ${r.score}/${r.total}',
        ),
        content: SizedBox(
          height: 200,
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              children: [
                for (var i = 0; i < r.key.length; i++)
                  Text(
                    '${i + 1}.${i < r.answers.length && r.answers[i] >= 0 ? _letters[r.answers[i]] : '—'}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: i < r.answers.length && r.answers[i] == r.key[i]
                          ? AppTheme.success
                          : AppTheme.danger,
                    ),
                  ),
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

  Future<void> _restoreKeyDraft() async {
    final draft = await OmrStore.loadKeyDraft();
    if (draft == null || draft.key.isEmpty) {
      await _problem('No saved key', 'No saved key found.');
      return;
    }
    if (!mounted) return; // the load can outlive the screen
    setState(() {
      _total = draft.total;
      _key = List<int>.filled(draft.total, -1);
      for (var i = 0; i < draft.total && i < draft.key.length; i++) {
        _key[i] = draft.key[i];
      }
      if (draft.paperTitle.isNotEmpty) _titleCtrl.text = draft.paperTitle;
    });
    _snack('Saved key restored (${draft.total} questions).');
  }
}

void _noopOmr() {}
