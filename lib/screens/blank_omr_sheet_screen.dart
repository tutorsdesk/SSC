import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../services/app_settings.dart';
import '../services/paper_pdf.dart';
import '../theme/design_tokens.dart';
import '../widgets/td_ui.dart';

/// A blank OMR sheet the teacher can print or share before the exam exists.
///
/// Two controls only — how many questions, and whether the sheet carries the
/// QR identity block. Nothing else belongs on a sheet that forty students are
/// about to fill in with a pen.
class BlankOmrSheetScreen extends StatefulWidget {
  const BlankOmrSheetScreen({super.key});

  @override
  State<BlankOmrSheetScreen> createState() => _BlankOmrSheetScreenState();
}

class _BlankOmrSheetScreenState extends State<BlankOmrSheetScreen> {
  static const _sizes = <int>[30, 50, 100];

  int _total = 30;

  /// Off by default: a plain sheet is the one that can be photocopied for any
  /// paper without confusing the scanner later.
  bool _includeQr = false;

  Uint8List? _preview;
  bool _rendering = true;
  bool _busy = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _render();
  }

  String get _title {
    final name = AppSettings.defaultName.trim();
    return name.isEmpty ? 'Blank OMR Sheet' : name;
  }

  Future<void> _render() async {
    final generation = ++_generation;
    setState(() => _rendering = true);
    Uint8List? page;
    try {
      final pages = await PaperPdf.renderOmrSheetPages(
        title: _title,
        total: _total,
        includeQr: _includeQr,
      );
      page = pages.isEmpty ? null : pages.first;
    } catch (_) {
      page = null;
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _preview = page;
      _rendering = false;
    });
  }

  void _selectSize(int index) {
    final safe = index.clamp(0, _sizes.length - 1).toInt();
    final total = _sizes[safe];
    if (total == _total) return;
    setState(() => _total = total);
    _render();
  }

  int get _sizeIndex {
    final at = _sizes.indexOf(_total);
    return at < 0 ? 0 : at;
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await PaperPdf.shareOmrSheet(
        title: _title,
        total: _total,
        includeQr: _includeQr,
      );
    } catch (_) {
      _toast('The sheet could not be shared on this device.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _print() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await PaperPdf.printOmrSheet(
        title: _title,
        total: _total,
        includeQr: _includeQr,
      );
    } catch (_) {
      _toast('Printing is not available on this device.');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter - 8,
              ),
              child: TdTopBar(
                title: 'Blank OMR Sheet',
                subtitle: "Tutor's Desk",
                onBack: () => Navigator.of(context).maybePop(),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  4,
                  AppSpacing.gutter,
                  20,
                ),
                children: [
                  TdSegmented(
                    labels: const ['30Q', '50Q', '100Q'],
                    index: _sizeIndex,
                    onChanged: _selectSize,
                  ),
                  const SizedBox(height: 14),
                  _previewCard(),
                  const SizedBox(height: 14),
                  TdCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Include QR Code',
                            style: TextStyle(
                              fontSize: 13.6,
                              fontWeight: FontWeight.w500,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                        Switch(
                          value: _includeQr,
                          onChanged: (on) {
                            setState(() => _includeQr = on);
                            _render();
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            _bottomBar(),
          ],
        ),
      ),
    );
  }

  Widget _previewCard() {
    final page = _preview;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: AppColors.hairline),
        boxShadow: AppShadows.card,
      ),
      child: AspectRatio(
        aspectRatio: 1 / 1.414,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            color: Colors.white,
            child: page == null
                ? Center(
                    child: _rendering
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: AppColors.emerald,
                            ),
                          )
                        : const Text(
                            'The sheet preview could not be drawn here.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.muted,
                            ),
                          ),
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.memory(
                        page,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                        gaplessPlayback: true,
                      ),
                      if (_rendering)
                        const Align(
                          alignment: Alignment.topRight,
                          child: Padding(
                            padding: EdgeInsets.all(8),
                            child: SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.emerald,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _bottomBar() => Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          10,
          AppSpacing.gutter,
          10,
        ),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.hairline)),
        ),
        child: Row(
          children: [
            Expanded(
              child: TdGhostButton(
                label: 'Share',
                icon: PhosphorIconsRegular.shareNetwork,
                onPressed: _busy ? null : _share,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TdPrimaryButton(
                label: 'Print Master',
                leadingIcon: PhosphorIconsRegular.printer,
                onPressed: _busy ? null : _print,
              ),
            ),
          ],
        ),
      );
}
