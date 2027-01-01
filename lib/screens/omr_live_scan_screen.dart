import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PathFillType;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../services/omr/omr_quality.dart';
import '../services/omr/omr_store.dart';
import '../theme/app_theme.dart';
import '../theme/design_tokens.dart';
import '../services/local_diagnostics.dart';
import '../widgets/motion_policy.dart';
import '../widgets/app_icon.dart';

/// One sheet, back from the scanner: its saved record plus the verdict
/// overlay drawn on its own photo, for the flash and the batch list.
class OmLiveSheet {
  final OmScanRecord record;
  final Uint8List? overlay;

  /// A quiet line about this sheet ("Different paper: Physics", "Roll
  /// unread") shown under the score toast. Null when there is nothing to
  /// say.
  final String? note;

  /// True when the sheet carries something a teacher should look at.
  final bool needsReview;

  /// The student's name when the sitting is linked to a class roster, so the
  /// toast can say `Nusrat Jahan (004521)` instead of a bare roll.
  final String? studentName;

  const OmLiveSheet({
    required this.record,
    this.overlay,
    this.note,
    this.needsReview = false,
    this.studentName,
  });
}

/// What the camera needs from the scanner screen to run a batch: the pill
/// text (which the scanner keeps current after a paper switch), whether
/// batch mode starts on, where a captured photo goes, and how to change the
/// paper without leaving the camera.
class OmLiveScanConfig {
  final ValueListenable<String> pill;
  final bool batchMode;
  final Future<OmLiveSheet?> Function(Uint8List bytes) onSheet;
  final Future<void> Function(BuildContext context) onPickPaper;

  const OmLiveScanConfig({
    required this.pill,
    required this.batchMode,
    required this.onSheet,
    required this.onPickPaper,
  });
}

/// Camera-first OMR capture.
///
/// Two modes share one camera pipeline:
///
///  • **Single** ([config] null) — the guided shot that pops with the photo
///    path, 'system' (fall back to the system camera) or null (cancelled).
///    This is what the setup screen has always used.
///  • **Batch** ([config] set) — the scanner screen's stack mode. Every
///    sheet that holds steady is captured, handed to the caller to scan and
///    file, and acknowledged with a haptic tick, a click and a one-second
///    toast — then the camera stays live for the next student. Leaving with
///    Done returns the whole sitting.
class OmLiveScanScreen extends StatefulWidget {
  final OmLiveScanConfig? config;

  const OmLiveScanScreen({super.key, this.config});

  @override
  State<OmLiveScanScreen> createState() => _OmLiveScanScreenState();
}

class _OmLiveScanScreenState extends State<OmLiveScanScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _starting = true;
  bool _foreground = true;
  int _cameraGeneration = 0;
  Future<void> _cameraWork = Future.value();
  String? _error;
  bool _capturing = false;

  OmFrameQuality? _quality;

  /// Leaky-bucket confidence toward auto-capture: +1 on a ready frame,
  /// -[_confidenceLoss] on a not-ready one (clamped to 0). A single
  /// tremor/blur frame no longer wipes all progress; a genuinely shaky
  /// or blurry hold still can't reach the target (it leaks faster than
  /// it fills).
  int _confidence = 0;
  DateTime _lastAnalyzed = DateTime.fromMillisecondsSinceEpoch(0);

  /// Auto-capture on/off. When off, the box still shows readiness (green =
  /// locked) but the user presses the shutter to capture.
  late bool _autoCapture;

  /// Stream health: some phones deliver no image-stream frames at all
  /// (preview works, analysis doesn't). A watchdog flips [_streamDead] so
  /// the guide stops pretending to be live and tells the user to frame
  /// manually and use the shutter.
  int _framesSeen = 0;
  bool _streamDead = false;
  Timer? _streamWatchdog;
  Timer? _desktopSampler;
  bool _samplingDesktop = false;

  // ── batch state ────────────────────────────────────────────────────
  /// Sheets filed in this sitting, in scan order.
  final List<OmLiveSheet> _sheets = [];

  /// True while a capture is being scanned and filed: the guide freezes and
  /// auto-capture cannot fire again.
  bool _filing = false;

  /// No second auto-capture before this instant. Long enough to move the
  /// finished sheet off the desk, short enough never to feel like a wait.
  DateTime _cooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);

  /// The camera must see the sheet leave the frame (or stop looking ready)
  /// before the same sheet can be captured twice.
  bool _mustClear = false;

  /// The toast shown over the live view after a capture.
  OmLiveSheet? _flash;
  Timer? _flashTimer;

  // At the ~15 fps analysis rate an uninterrupted run to target takes
  // ~0.55 s, which is the "held steady for about half a second" the batch
  // mode promises; the leak lets a real capture land in roughly 0.6-1.2 s
  // of "mostly good" framing instead of demanding 15 perfect frames.
  static const _confidenceTarget = 8;
  static const _confidenceLoss = 3;
  static const _minFrameGap = Duration(milliseconds: 66);
  static const _minFrameGapHunt = Duration(milliseconds: 90);
  static const _streamDeadline = Duration(milliseconds: 2500);
  static const _cooldown = Duration(milliseconds: 1200);
  static const _flashFor = Duration(milliseconds: 1200);

  OmLiveScanConfig? get _config => widget.config;
  bool get _batch => _config != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _autoCapture = _config?.batchMode ?? true;
    _start();
  }

  Future<void> _start() {
    final generation = ++_cameraGeneration;
    // Serialize open/dispose so a fast background/resume cannot create two
    // controllers or dispose the replacement while its stream is starting.
    _cameraWork = _cameraWork.then((_) => _open(generation));
    return _cameraWork;
  }

  bool _current(int generation) =>
      mounted && _foreground && generation == _cameraGeneration;

  Future<void> _open(int generation) async {
    if (!_current(generation)) return;
    setState(() {
      _starting = true;
      _error = null;
      _framesSeen = 0;
      _streamDead = false;
      _capturing = false;
      _quality = null;
      _confidence = 0;
    });
    _streamWatchdog?.cancel();
    _desktopSampler?.cancel();
    CameraController? opening;
    try {
      final cameras = await availableCameras();
      if (!_current(generation)) return;
      if (cameras.isEmpty) throw CameraException('CameraUnavailable', '');
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
      );
      opening = controller;
      await controller.initialize();
      if (!_current(generation)) {
        await _teardown(controller);
        return;
      }
      _controller = controller;
      if (controller.supportsImageStreaming()) {
        try {
          await controller.startImageStream((frame) {
            if (_current(generation)) _onFrame(frame);
          });
        } catch (_) {
          // Actual stream absence is shown by the watchdog, not a fake scan.
        }
        if (!_current(generation)) return; // lifecycle queued teardown
        _streamWatchdog = Timer(_streamDeadline, () {
          if (!_current(generation) || _framesSeen > 0) return;
          setState(() => _streamDead = true);
        });
      } else if (Platform.isWindows) {
        // camera_windows has no image stream. Sample full-resolution stills
        // periodically and run the same sheet/mark/sharpness detector on them.
        _streamDead = false;
        _desktopSampler?.cancel();
        _desktopSampler = Timer.periodic(
          const Duration(milliseconds: 900),
          (_) => _sampleDesktopFrame(generation),
        );
        unawaited(_sampleDesktopFrame(generation));
      } else {
        _streamDead = true;
      }
      if (_current(generation)) setState(() => _starting = false);
    } catch (error, stack) {
      unawaited(LocalDiagnostics.record(error, stack, scope: 'camera'));
      if (opening != null) {
        if (identical(_controller, opening)) _controller = null;
        await _teardown(opening);
      }
      if (!_current(generation)) return;
      final denied =
          error is CameraException && error.code == 'CameraAccessDenied';
      setState(() {
        _starting = false;
        _error = denied
            ? 'Camera permission is off. Allow it in settings, or use the '
                'gallery instead.'
            : 'Camera could not start. Use the gallery instead.';
      });
    }
  }

  DateTime _lastUi = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _sampleDesktopFrame(int generation) async {
    final controller = _controller;
    if (!_current(generation) ||
        _samplingDesktop ||
        _capturing ||
        controller == null ||
        !controller.value.isInitialized) {
      return;
    }
    _samplingDesktop = true;
    try {
      final file = await controller.takePicture();
      if (!_current(generation)) return;
      final quality = OmQuality.analyzeEncoded(await file.readAsBytes());
      if (!_current(generation)) return;
      _quality = quality;
      _framesSeen++;
      _confidence = quality.ready
          ? math.min(_confidence + 1, 3)
          : math.max(_confidence - 1, 0);
      if (mounted) setState(() {});
      // Two consecutive good samples prevent a single blurred still from
      // completing the scan while keeping desktop capture responsive.
      if (_autoCapture && _confidence >= 2 && _current(generation)) {
        _desktopSampler?.cancel();
        if (_batch) {
          await _submit(await file.readAsBytes());
        } else {
          Navigator.of(context).pop(file.path);
        }
      }
    } catch (error, stack) {
      unawaited(
        LocalDiagnostics.record(error, stack, scope: 'windows-camera-sample'),
      );
    } finally {
      _samplingDesktop = false;
    }
  }

  /// True when the sheet in frame is good enough to take in batch mode.
  bool _batchReady(OmFrameQuality q) => omrBatchReady(q);

  void _onFrame(CameraImage frame) {
    // While a capture is being processed the guidance can't change the
    // outcome — skip the analysis instead of burning CPU on every frame.
    if (!mounted || !_foreground || _capturing) return;
    final now = DateTime.now();
    // Analyse every 66 ms while the sheet is locked (the capture streak
    // needs the cadence) and every ~90 ms while hunting (the box is a
    // static guide then, so coarser updates are invisible).
    final gap = _quality?.ready == true ? _minFrameGap : _minFrameGapHunt;
    if (now.difference(_lastAnalyzed) < gap) return;
    _lastAnalyzed = now;
    OmFrameQuality q;
    try {
      q = OmQuality.analyze(frame);
    } catch (_) {
      return; // skip a malformed frame; keep the last guidance
    }
    if (_framesSeen == 0) {
      _streamWatchdog?.cancel();
      if (mounted && _streamDead) setState(() => _streamDead = false);
    }
    _framesSeen++;
    final prev = _quality;
    _quality = q;
    // A sheet that has been taken has to leave the frame before the same
    // sheet can be taken again — the guard against double-scanning one
    // student twice.
    if (_mustClear && !(q.ready && (_batch ? _batchReady(q) : true))) {
      _mustClear = false;
    }
    final good = _batch ? _batchReady(q) : q.ready;
    _confidence = good
        ? (_confidence + 1 > _confidenceTarget
            ? _confidenceTarget
            : _confidence + 1)
        : (_confidence - _confidenceLoss < 0
            ? 0
            : _confidence - _confidenceLoss);
    if (_autoCapture &&
        !_filing &&
        !_mustClear &&
        _confidence >= _confidenceTarget &&
        now.isAfter(_cooldownUntil) &&
        !_capturing) {
      _confidence = 0;
      _capture();
      return;
    }
    // Rebuild only when the guidance visibly changes, or at most every
    // ~0.4 s while the metrics keep moving.
    final changed = prev == null ||
        prev.ready != q.ready ||
        prev.marks != q.marks ||
        (prev.quad == null) != (q.quad == null) ||
        (prev.sharpness >= 40) != (q.sharpness >= 40) ||
        now.difference(_lastUi) > const Duration(milliseconds: 400);
    if (changed && mounted) {
      _lastUi = now;
      setState(() {});
    }
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (!_foreground ||
        _capturing ||
        _samplingDesktop ||
        controller == null ||
        !controller.value.isInitialized) return;
    final generation = _cameraGeneration;
    setState(() => _capturing = true);
    try {
      final file = await controller.takePicture();
      if (_batch) {
        if (_current(generation)) {
          await _submit(await file.readAsBytes());
        }
      } else if (_current(generation)) {
        Navigator.of(context).pop(file.path);
        return;
      }
    } catch (_) {
      if (_current(generation)) HapticFeedback.mediumImpact();
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  /// Sends one capture to the scanner, then keeps the camera live.
  Future<void> _submit(Uint8List bytes) async {
    final config = _config;
    if (config == null || _filing) return;
    setState(() {
      _filing = true;
      _confidence = 0;
    });
    OmLiveSheet? sheet;
    try {
      sheet = await config.onSheet(bytes);
    } catch (error, stack) {
      unawaited(LocalDiagnostics.record(error, stack, scope: 'omr-batch'));
    }
    if (!mounted) return;
    if (sheet == null) {
      // The scanner could not read this sheet: say so quietly and let the
      // teacher re-frame, instead of pretending something was filed.
      setState(() {
        _filing = false;
        _mustClear = true;
        _cooldownUntil = DateTime.now().add(const Duration(milliseconds: 400));
      });
      HapticFeedback.selectionClick();
      return;
    }
    _sheets.add(sheet);
    // A tick you can feel with the phone held at the desk, plus the click
    // the camera shutter makes — no audio plugin, no file to ship.
    HapticFeedback.mediumImpact();
    SystemSound.play(SystemSoundType.click);
    _flashTimer?.cancel();
    _flashTimer = Timer(_flashFor, () {
      if (mounted) setState(() => _flash = null);
    });
    setState(() {
      _flash = sheet;
      _filing = false;
      _mustClear = true;
      _cooldownUntil = DateTime.now().add(_cooldown);
      _confidence = 0;
    });
  }

  /// The toast is dismissed early when the teacher moves on, not held.
  void _dismissFlash() {
    _flashTimer?.cancel();
    if (mounted) setState(() => _flash = null);
  }

  void _rescanLast() {
    final last = _flash;
    _dismissFlash();
    if (last == null) return;
    setState(() {
      _sheets.removeWhere((s) => s.record.id == last.record.id);
      _mustClear = false;
      _cooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);
      _confidence = 0;
    });
  }

  void _finish() {
    if (_filing) return;
    Navigator.of(context).pop(OmLiveResult(sheets: List.of(_sheets)));
  }

  void _close() {
    if (_filing) return;
    if (_batch) {
      Navigator.of(context).pop(OmLiveResult(sheets: List.of(_sheets)));
      return;
    }
    Navigator.of(context).pop();
  }

  void _useSystem() {
    if (_capturing) return;
    if (_batch) {
      _openGallery();
      return;
    }
    Navigator.of(context).pop('system');
  }

  void _openGallery() {
    if (_capturing || _filing) return;
    Navigator.of(context).pop(
      OmLiveResult(sheets: List.of(_sheets), gallery: true),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _foreground) return;
    _foreground = resumed;
    if (resumed) {
      // Restart even when pause cleared the controller.
      unawaited(_start());
    } else {
      _cameraGeneration++;
      _streamWatchdog?.cancel();
      _desktopSampler?.cancel();
      final controller = _controller;
      _controller = null;
      if (mounted) setState(() => _starting = true);
      if (controller != null) {
        _cameraWork = _cameraWork.then((_) => _teardown(controller));
      }
    }
  }

  Future<void> _teardown(CameraController controller) async {
    try {
      await controller.stopImageStream();
    } catch (_) {}
    try {
      await controller.dispose();
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _foreground = false;
    _cameraGeneration++;
    _streamWatchdog?.cancel();
    _desktopSampler?.cancel();
    _flashTimer?.cancel();
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      _cameraWork = _cameraWork.then((_) => _teardown(controller));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_starting)
              const Center(
                child: ActivityIndicator(size: 26, color: Colors.white),
              )
            else if (_error != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AppIcon(
                        PhosphorIcons.cameraSlash,
                        size: 44,
                        color: Colors.white,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextButton(
                        onPressed: _useSystem,
                        child: const Text('Open gallery instead'),
                      ),
                    ],
                  ),
                ),
              )
            else if (controller != null && controller.value.isInitialized) ...[
              CameraPreview(controller),
              Positioned.fill(
                child: CustomPaint(
                  painter: _GuidePainter(
                    quality: _quality,
                    streak: _confidence,
                    readyStreak: _confidenceTarget,
                    streamDead: _streamDead,
                    autoCapture: _autoCapture,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ],
            // Top bar: close, the paper pill, and the batch counter.
            Positioned(
              top: 8,
              left: 8,
              right: 8,
              child: Row(
                children: [
                  _round(PhosphorIcons.x, _close),
                  const SizedBox(width: 8),
                  if (_batch) _pill(),
                  const Spacer(),
                  if (_batch && _sheets.isNotEmpty) ...[
                    _counterPill(),
                    const SizedBox(width: 8),
                    _doneButton(),
                  ] else if (!_batch)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        'OMR live scan',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // Capture flash.
            if (_flash != null)
              Positioned(
                left: 12,
                right: 12,
                top: 62,
                child: _flashCard(_flash!),
              ),
            // Bottom controls.
            if (!_starting && _error == null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 16,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_filing)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: Text(
                          'Reading the sheet…',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _round(
                          PhosphorIcons.imagesDuotone,
                          _openGallery,
                          label: 'Gallery',
                        ),
                        const SizedBox(width: 14),
                        GestureDetector(
                          onTap: _capturing || _filing ? null : _capture,
                          child: Container(
                            width: 74,
                            height: 74,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white,
                            ),
                            child: _capturing || _filing
                                ? const Padding(
                                    padding: EdgeInsets.all(20),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: AppColors.omr,
                                    ),
                                  )
                                : const AppIcon(
                                    PhosphorIcons.camera,
                                    color: AppColors.omr,
                                    size: 34,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        GestureDetector(
                          onTap: () =>
                              setState(() => _autoCapture = !_autoCapture),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  _autoCapture ? AppColors.omr : Colors.black54,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: _autoCapture
                                    ? AppColors.omr
                                    : Colors.white54,
                              ),
                            ),
                            child: Text(
                              _batch
                                  ? (_autoCapture ? 'Batch: ON' : 'Batch: OFF')
                                  : (_autoCapture ? 'Auto: ON' : 'Auto: OFF'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// `Physics · 30Q · Set ক` — tap to switch paper without leaving the
  /// camera. The scanner screen owns the papers, so it supplies the text
  /// (a listenable, so a switch updates this pill in place) and shows the
  /// picker on top of this route.
  Widget _pill() {
    final config = _config!;
    return ValueListenableBuilder<String>(
      valueListenable: config.pill,
      builder: (context, text, _) => GestureDetector(
        onTap: _filing ? null : () => config.onPickPaper(context),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 220),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.62),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white24),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppIcon(
                PhosphorIcons.caretRight,
                size: 12,
                color: Colors.white70,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _counterPill() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.62),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white24),
        ),
        child: Text(
          '${_sheets.length} scanned',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  Widget _doneButton() => GestureDetector(
        onTap: _finish,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: AppColors.omr,
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Text(
            'Done',
            style: TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );

  static String rollOrDash(String roll) => roll.isEmpty ? '—' : roll;

  /// The one-second payoff: the sheet's own photo with its verdicts, and
  /// the score in words.
  /// `Nusrat Jahan (004521)` with a roster, `Roll 004521` without.
  static String _who(OmLiveSheet sheet) {
    final name = sheet.studentName?.trim() ?? '';
    final roll = rollOrDash(sheet.record.roll);
    if (name.isEmpty) return 'Roll $roll';
    return '$name ($roll)';
  }

  Widget _flashCard(OmLiveSheet sheet) {
    final flagged = sheet.needsReview;
    final accent = flagged ? const Color(0xFFE08700) : const Color(0xFF12A150);
    final total = sheet.record.total;
    return GestureDetector(
      onTap: _dismissFlash,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.78),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: accent, width: 1.4),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 46,
                height: 60,
                child: sheet.overlay == null
                    ? Container(
                        color: Colors.white12,
                        child: const AppIcon(
                          PhosphorIcons.fileText,
                          size: 20,
                          color: Colors.white70,
                        ),
                      )
                    : Image.memory(
                        sheet.overlay!,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${_who(sheet)} · ${sheet.record.score}/$total '
                    '${flagged ? '!' : '✓'}',
                    style: TextStyle(
                      color: accent,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (sheet.note != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        sheet.note!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  GestureDetector(
                    onTap: _rescanLast,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white12,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'Rescan',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _round(Object icon, VoidCallback onTap, {String? label}) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          height: 40,
          padding: EdgeInsets.symmetric(horizontal: label == null ? 0 : 12),
          width: label == null ? 40 : null,
          decoration: const BoxDecoration(
            color: Colors.black54,
            shape: BoxShape.rectangle,
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(icon, color: Colors.white, size: 21),
              if (label != null) ...[
                const SizedBox(width: 6),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
}

/// What the camera hands back to the scanner screen.
class OmLiveResult {
  /// Every sheet filed during the sitting, in scan order.
  final List<OmLiveSheet> sheets;

  /// True when the teacher asked for a gallery import instead of the
  /// camera — the scanner screen opens the picker and stays in the batch.
  final bool gallery;

  /// True when the teacher asked to go back to the answer key.
  final bool editKey;

  const OmLiveResult({
    this.sheets = const [],
    this.gallery = false,
    this.editKey = false,
  });
}

/// Draws the dimmed area outside the centred A4 guide, the guide frame with
/// corner brackets, and the readiness progress arc.
class _GuidePainter extends CustomPainter {
  final OmFrameQuality? quality;
  final int streak;
  final int readyStreak;
  final bool streamDead;
  final bool autoCapture;

  _GuidePainter({
    required this.quality,
    required this.streak,
    required this.readyStreak,
    required this.streamDead,
    this.autoCapture = true,
  });

  static const double _aspect = 1654 / 2339; // A4 (page width / height)

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final q = quality;
    final quad = q?.quad;

    // ── Detected sheet: draw the live bounding box on its edges ──
    if (quad != null && (q?.frameW ?? 0) > 0 && (q?.frameH ?? 0) > 0) {
      final s = math.max(w / q!.frameW, h / q!.frameH);
      final offX = (w - q!.frameW * s) / 2;
      final offY = (h - q!.frameH * s) / 2;
      final pts = <Offset>[
        for (final p in quad) Offset(offX + p.dx * s, offY + p.dy * s),
      ];
      // Dim everything outside the detected sheet.
      final path = Path()
        ..addRect(Rect.fromLTWH(0, 0, w, h))
        ..addPolygon(pts, true);
      path.fillType = PathFillType.evenOdd;
      canvas.drawPath(path, Paint()..color = const Color(0x73000000));
      // Teal = a real OMR sheet is detected and readable, amber = it is still
      // being aligned. Red stays reserved for a genuine fault, so the colour
      // alone tells the teacher whether to hold still or stop.
      final color =
          q!.ready ? const Color(0xFF087F8C) : const Color(0xFFE8B23A);
      final edge = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round
        ..color = color;
      for (var i = 0; i < 4; i++) {
        canvas.drawLine(pts[i], pts[(i + 1) % 4], edge);
      }
      final dot = Paint()..color = color;
      for (final p in pts) {
        canvas.drawCircle(p, 7, dot);
      }
      // Status above the sheet (its bottom edge is usually near the
      // screen bottom).
      final topY = math.min(
        math.min(pts[0].dy, pts[1].dy),
        math.min(pts[2].dy, pts[3].dy),
      );
      final textY = topY - 46;
      if (textY > 70) {
        _statusRow(canvas, w, q, textY);
      }
      return;
    }

    // ── No sheet yet: static A4 guide for framing ──
    // Largest A4-portrait guide that fits inside 82% of the *constraining*
    // side (on a portrait phone that's the width, on a short landscape
    // screen it's the height) — so the frame always fits on screen.
    final gw = math.min(w, h * _aspect) * 0.82;
    final gh = gw / _aspect;
    final gx = (w - gw) / 2;
    final gy = (h - gh) / 2;
    final guide = Rect.fromLTWH(gx, gy, gw, gh);
    final r = 14.0;

    // Dim outside the guide.
    final dim = Paint()..color = const Color(0x73000000);
    canvas.drawRect(Rect.fromLTWH(0, 0, w, gy), dim);
    canvas.drawRect(Rect.fromLTWH(0, gy, gx, gh), dim);
    canvas.drawRect(Rect.fromLTWH(gx + gw, gy, w - gx - gw, gh), dim);
    canvas.drawRect(Rect.fromLTWH(0, gy + gh, w, h - gy - gh), dim);

    // Guide border — red: no OMR sheet detected yet.
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color =
          streamDead ? const Color(0xD9FF5252) : AppColors.omr.withOpacity(.85);
    canvas.drawRRect(
      RRect.fromRectAndRadius(guide, Radius.circular(r)),
      border,
    );

    // Corner brackets.
    final bracket = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    bracket.color = streamDead ? const Color(0xFFFF5252) : AppColors.omr;
    final L = gw * 0.10;
    final tl = Offset(gx, gy);
    final tr = Offset(gx + gw, gy);
    final bl = Offset(gx, gy + gh);
    final br = Offset(gx + gw, gy + gh);
    canvas.drawLine(tl + Offset(L, 0), tl, bracket);
    canvas.drawLine(tl + Offset(0, L), tl, bracket);
    canvas.drawLine(tr - Offset(L, 0), tr, bracket);
    canvas.drawLine(tr + Offset(0, L), tr, bracket);
    canvas.drawLine(bl + Offset(L, 0), bl, bracket);
    canvas.drawLine(bl - Offset(0, L), bl, bracket);
    canvas.drawLine(br - Offset(L, 0), br, bracket);
    canvas.drawLine(br + Offset(0, L), br, bracket);

    // Status row under the guide.
    final textY = gy + gh + 26;
    if (textY < h - 120) {
      if (streamDead) {
        // The phone isn't delivering analysis frames — be honest about
        // it and fall back to manual framing with the static guide.
        final tp = TextPainter(
          text: const TextSpan(
            text:
                'Live detection is unavailable on this phone — line the sheet up inside the guide, then press the shutter.',
            style: TextStyle(color: Colors.white, fontSize: 12.5, height: 1.35),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: w - 24);
        tp.paint(canvas, Offset((w - tp.width) / 2, textY));
        return;
      }
      _statusRow(canvas, w, q, textY);
    }
  }

  /// Shared status row: Sheet / Marks / Sharp indicators plus either the
  /// fix-hint line or the auto-capture progress bar, centred on screen.
  void _statusRow(Canvas canvas, double w, OmFrameQuality? q, double textY) {
    final sheetOk = q?.quad != null;
    final marks = q?.marks ?? 0;
    final sharpOk = (q?.sharpness ?? 0) >= 40;
    final ty = TextPainter(
      text: TextSpan(
        children: [
          TextSpan(
            text: '${sheetOk ? '✓' : '•'} Sheet',
            style: TextStyle(
              color: sheetOk ? const Color(0xFF57D9A3) : Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          TextSpan(
            text: '      ${marks >= 2 ? '✓' : '•'} Marks $marks/4',
            style: TextStyle(
              color: marks >= 2 ? const Color(0xFF57D9A3) : Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          TextSpan(
            text: '      ${sharpOk ? '✓' : '•'} Sharp',
            style: TextStyle(
              color: sharpOk ? const Color(0xFF57D9A3) : Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: w - 16);
    ty.paint(canvas, Offset((w - ty.width) / 2, textY));

    // Reason / progress line.
    final reason = q?.reason;
    final progress = (streak / readyStreak).clamp(0.0, 1.0);
    if (reason != null) {
      final tp = TextPainter(
        text: TextSpan(
          text: reason,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            height: 1.3,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: w - 32);
      tp.paint(canvas, Offset((w - tp.width) / 2, textY + 26));
    } else {
      // Ready: show the capture-progress bar.
      final barW = (w - 32) * 0.5;
      final barX = (w - barW) / 2;
      final barY = textY + 30.0;
      final bg = Paint()..color = Colors.white24;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(barX, barY, barW, 6),
          const Radius.circular(3),
        ),
        bg,
      );
      final fg = Paint()..color = const Color(0xFF57D9A3);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(barX, barY, barW * progress, 6),
          const Radius.circular(3),
        ),
        fg,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: autoCapture ? 'Capturing when ready…' : 'Sheet locked',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            height: 1.3,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: w - 32);
      tp.paint(canvas, Offset((w - tp.width) / 2, barY + 12));
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) =>
      old.quality != quality ||
      old.streak != streak ||
      old.streamDead != streamDead ||
      old.autoCapture != autoCapture;
}
