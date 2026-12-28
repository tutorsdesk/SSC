import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutors_desk/controllers/paper_controller.dart';
import 'package:tutors_desk/data/questions_data.dart';
import 'package:tutors_desk/models/paper_draft.dart';
import 'package:tutors_desk/services/paper_composer.dart';

import 'support/bank_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BankFixture.ensureLoaded);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  PaperController controller() => PaperController(
        composer: PaperComposer(
          mcqBank: allMCQs,
          saqBank: allSAQs,
          cqBank: allCQs,
          random: Random(3),
        ),
      );

  test('autosave writes the draft under the scoped key', () async {
    final c = controller();
    await c.initialize(restore: false);
    c.update(const PaperDraft(title: 'Draft one'));
    await c.flush();

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(PaperController.scopedDraftKey);
    expect(raw, isNotNull);
    expect(raw, contains('Draft one'));
  });

  test('a new controller restores the saved draft', () async {
    final first = controller();
    await first.initialize(restore: false);
    first.update(const PaperDraft(title: 'Restore me', mcqCount: 12));
    await first.flush();

    final second = controller();
    await second.initialize();
    expect(second.draft.title, 'Restore me');
    expect(second.draft.mcqCount, 12);
    expect(second.saveError, isNull);
  });

  test('clearStoredDraft removes the draft and is not rewritten on dispose',
      () async {
    final c = controller();
    await c.initialize(restore: false);
    c.update(const PaperDraft(title: 'To be saved'));
    await c.flush();

    await c.clearStoredDraft();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PaperController.scopedDraftKey), isNull);

    c.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(prefs.getString(PaperController.scopedDraftKey), isNull);
  });

  test('editing after a clear starts a new draft', () async {
    final c = controller();
    await c.initialize(restore: false);
    c.update(const PaperDraft(title: 'First'));
    await c.clearStoredDraft();

    c.update(const PaperDraft(title: 'Second'));
    await c.flush();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PaperController.scopedDraftKey), contains('Second'));
  });
}
