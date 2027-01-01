import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tutors_desk/data/bangla_1st/bangla_1st_literature_questions.dart';
import 'package:tutors_desk/data/bangla_2nd/bangla_2nd_written_questions.dart';
import 'package:tutors_desk/models/paper_draft.dart';
import 'package:tutors_desk/services/paper_composer.dart';
import 'package:tutors_desk/services/paper_snapshot.dart';

/// A draft is autosaved as JSON and restored on the next launch. The question
/// bank it points at can change in between (the catalogue is synced), so the
/// restore has to survive an id that no longer exists instead of throwing and
/// costing the teacher the whole paper.
void main() {
  const draft = PaperDraft(subjectId: 'bangla_1st', title: 'পুরনো খাতা');

  Map<String, dynamic> encode(ComposedPaper paper) => jsonDecode(
        jsonEncode(PaperSnapshot(draft, paper).toJson()),
      ) as Map<String, dynamic>;

  test('restores a saved paper unchanged when every id still exists', () {
    final literature = banglaFirstLiteratureQuestions.take(2).toList();
    final written = bangla2ndWrittenQuestions.take(2).toList();
    final json = encode(
      ComposedPaper(
        literature: literature,
        written: written,
        cqAnswers: 1,
        saqAnswers: 2,
        marks: 100,
        minutes: 180,
      ),
    );

    final restored = PaperSnapshot.fromJson(json).paper!;

    expect(restored.literature.map((q) => q.id), literature.map((q) => q.id));
    expect(restored.written.map((q) => q.id), written.map((q) => q.id));
    expect(restored.marks, 100);
    expect(restored.minutes, 180);
    expect(restored.note, 'সবগুলো প্রশ্নের উত্তর দাও।');
  });

  test('drops a question the bank no longer has instead of failing', () {
    final kept = banglaFirstLiteratureQuestions.first;
    final keptWritten = bangla2ndWrittenQuestions.first;
    final json = encode(
      ComposedPaper(
        literature: [kept],
        written: [keptWritten],
        marks: 100,
        minutes: 180,
      ),
    );
    final paper = json['paper'] as Map<String, dynamic>;
    paper['literature'] = [kept.id, 'retired_by_a_bank_sync'];
    paper['written'] = [keptWritten.id, 'retired_written_id'];

    final restored = PaperSnapshot.fromJson(json);

    expect(restored.draft.title, 'পুরনো খাতা');
    expect(restored.paper!.literature.map((q) => q.id), [kept.id]);
    expect(restored.paper!.written.map((q) => q.id), [keptWritten.id]);
    expect(restored.paper!.marks, 100);
  });

  test('a paper whose every literature id is gone restores as empty, not dead',
      () {
    final json = encode(
      ComposedPaper(
        literature: [banglaFirstLiteratureQuestions.first],
        marks: 100,
        minutes: 180,
      ),
    );
    (json['paper'] as Map<String, dynamic>)['literature'] = ['gone_1'];
    (json['paper'] as Map<String, dynamic>)['written'] = ['gone_2'];

    final restored = PaperSnapshot.fromJson(json);

    expect(restored.paper, isNotNull);
    expect(restored.paper!.literature, isEmpty);
    expect(restored.paper!.written, isEmpty);
  });
}
