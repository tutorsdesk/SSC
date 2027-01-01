import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/subject_info.dart';
import '../services/app_settings.dart';
import '../theme/design_tokens.dart';
import 'td_ui.dart';

/// What the teacher filled in the Add-a-paper dialog.
class AddPaperDraft {
  final String title;
  final String subject;
  final String year;

  /// True when the pages come as photos, false when they come as a PDF.
  final bool fromPhotos;

  const AddPaperDraft({
    required this.title,
    required this.subject,
    required this.year,
    required this.fromPhotos,
  });
}

/// Add a board/model paper that was not generated in the app.
///
/// One language for the whole dialog: the app's Language setting decides
/// whether the title, the field labels, the validation message *and* the three
/// buttons read Bangla or English. The year defaults to the current one instead
/// of a frozen literal, so nobody has to retype 2027 next January.
class AddPaperDialog extends StatefulWidget {
  /// Overrides [AppSettings.sheetLanguage] (tests, and any caller that already
  /// knows the language).
  final String? language;

  const AddPaperDialog({super.key, this.language});

  @override
  State<AddPaperDialog> createState() => _AddPaperDialogState();
}

class _AddPaperDialogState extends State<AddPaperDialog> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _otherSubject = TextEditingController();
  late final TextEditingController _year = TextEditingController(
    text: DateTime.now().year.toString(),
  );
  late String _subject = allSubjects.first.bengaliName;

  static const _other = 'অন্যান্য';

  @override
  void dispose() {
    _title.dispose();
    _otherSubject.dispose();
    _year.dispose();
    super.dispose();
  }

  String get _lang =>
      widget.language ?? AppSettings.sheetLanguage.value;

  bool get _bengali => _lang != 'en';

  String _t(String english, String bengali) => _bengali ? bengali : english;

  void _submit({required bool fromPhotos}) {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final other = _otherSubject.text.trim();
    Navigator.of(context).pop(
      AddPaperDraft(
        title: _title.text.trim(),
        subject: _subject == _other
            ? (other.isEmpty ? _other : other)
            : _subject,
        year: _year.text.trim(),
        fromPhotos: fromPhotos,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.dialog),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
          child: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _t('Add a paper', 'নতুন প্রশ্নপত্র যোগ করো'),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _t(
                      'A board or model paper you already have, as photos or '
                          'a PDF.',
                      'আপনার কাছে থাকা বোর্ড বা মডেল প্রশ্নপত্র — ছবি বা PDF '
                          'হিসেবে যোগ করুন।',
                    ),
                    style: const TextStyle(
                      fontSize: 12.2,
                      color: AppColors.muted,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _title,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: _t(
                        'Title (e.g. Model Test 1 — Mathematics)',
                        'শিরোনাম (যেমন: মডেল পরীক্ষা ১ — গণিত)',
                      ),
                      isDense: true,
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? _t('Enter a title', 'শিরোনাম লিখুন')
                        : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _subject,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: _t('Subject', 'বিষয়'),
                      isDense: true,
                    ),
                    items: [
                      for (final s in [
                        ...allSubjects.map((s) => s.bengaliName),
                        _other,
                      ])
                        DropdownMenuItem(
                          value: s,
                          child: Text(s, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) =>
                        setState(() => _subject = v ?? _subject),
                  ),
                  if (_subject == _other) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _otherSubject,
                      decoration: InputDecoration(
                        labelText: _t('Subject name', 'বিষয়ের নাম'),
                        isDense: true,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _year,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: _t('Year', 'বছর'),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: TdPrimaryButton(
                          label: _t('From photos', 'ছবি থেকে'),
                          leadingIcon: PhosphorIconsRegular.image,
                          onPressed: () => _submit(fromPhotos: true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TdGhostButton(
                          label: _t('From PDF', 'PDF থেকে'),
                          icon: PhosphorIconsRegular.filePdf,
                          onPressed: () => _submit(fromPhotos: false),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.muted,
                      ),
                      child: Text(_t('Cancel', 'বাতিল')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
