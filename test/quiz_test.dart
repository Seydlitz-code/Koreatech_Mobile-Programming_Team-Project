import 'dart:io';

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_search_app/ai/claude_client.dart';
import 'package:pdf_search_app/ai/pipeline.dart';
import 'package:pdf_search_app/ai/quiz.dart';
import 'package:pdf_search_app/ai/quotes.dart';
import 'package:pdf_search_app/db.dart';
import 'package:pdf_search_app/library.dart';
import 'package:pdf_search_app/search.dart';
import 'package:pdf_search_app/store.dart';

class FakeModel implements JsonModel {
  FakeModel(this.replies);
  final List<Map<String, Object?>> replies;
  var calls = 0;

  @override
  Future<Map<String, Object?>> complete({
    required String system,
    required String user,
    required Map<String, Object?> schema,
    required String effort,
    bool fast = false,
  }) async => replies[calls++];
}

Map<String, Object?> q(
  String type, {
  String concept = '학습률',
  String? question = '질문',
  List<String> choices = const [],
  int? index,
  bool? yes,
  String? word,
  int doc = 1,
  int page = 1,
  String quote = '학습률이 너무 크면 발산한다',
}) => {
  'concept': concept,
  'type': type,
  'question': question,
  'choices': choices,
  'answer_index': index,
  'answer_bool': yes,
  'answer_text': word,
  'explanation': '설명',
  'source_doc_id': doc,
  'source_page': page,
  'quote': quote,
};

void main() {
  late AppDb appDb;
  late AppStore store;
  late SearchEngine engine;

  setUp(() {
    appDb = AppDb.inMemory();
    store = AppStore(appDb);
    engine = SearchEngine(appDb);
  });
  tearDown(() => appDb.db.dispose());

  PdfDoc addDoc(String title, List<String> pages) {
    appDb.db.execute(
      'INSERT INTO document (title, file_path, file_hash, page_count, indexed_pages) '
      'VALUES (?, ?, ?, ?, ?)',
      [title, '/x/$title.pdf', title, pages.length, pages.length],
    );
    final id = appDb.db.lastInsertRowId;
    for (var i = 0; i < pages.length; i++) {
      appDb.db.execute(
        'INSERT INTO chunk (doc_id, page_no, text, compact) VALUES (?, ?, ?, ?)',
        [id, i + 1, pages[i], AppDb.compact(pages[i])],
      );
    }
    return PdfLibrary(
      appDb,
      storageDir: Directory.systemTemp,
    ).documents().firstWhere((d) => d.id == id);
  }

  group('QuizMaker.validate', () {
    test('원문에 없는 구절, 형식 오류, 모르는 개념의 문제는 버리고 출처를 고친다', () {
      final doc = addDoc('강의', ['경사하강법 소개', '학습률이 너무 크면 발산한다']);
      final raw = {
        'questions': [
          q('ox', yes: false, doc: doc.id, page: 1), // 1쪽이 아니라 2쪽에 있음
          q('ox', yes: true, doc: doc.id, page: 2, quote: '학습률은 항상 0.01이다'),
          q(
            'mcq',
            doc: doc.id,
            page: 2,
            choices: ['a', 'b', 'c'],
            index: 0,
          ), // 보기 3개
          q(
            'mcq',
            doc: doc.id,
            page: 2,
            choices: ['a', 'b', 'c', 'd'],
            index: 4,
          ),
          q('ox', concept: '모멘텀', yes: true, doc: doc.id, page: 2),
          q(
            'mcq',
            doc: doc.id,
            page: 2,
            choices: ['발산', '수렴', '정지', '과적합'],
            index: 0,
          ),
        ],
      };

      final out = QuizMaker.validate(
        raw,
        const [QuizTarget('학습 률')],
        [(doc.id, 1), (doc.id, 2)],
        QuoteVerifier(appDb),
      );

      expect(out.map((x) => x.type), [QuizType.ox, QuizType.mcq]);
      expect(out.first.page, 2);
      expect(out.first.concept, '학습 률'); // 요청한 이름으로 맞춘다
      expect(out.last.answerIndex, 0);
    });

    test('빈칸 문제는 앱이 원문 구절에서 빈칸을 만든다', () {
      final doc = addDoc('강의', ['학습률이 너무 크면 발산한다']);
      final out = QuizMaker.validate(
        {
          'questions': [
            q('cloze', question: null, word: '발 산', doc: doc.id),
            q('cloze', question: null, word: '수렴', doc: doc.id),
          ],
        },
        const [QuizTarget('학습률')],
        [(doc.id, 1)],
        QuoteVerifier(appDb),
      );

      expect(out.single.question, '학습률이 너무 크면 ____한다');
      expect(out.single.answer, '발산');
    });
  });

  group('채점', () {
    const cloze = QuizQuestion(
      concept: '학습률',
      type: QuizType.cloze,
      question: '____',
      answer: '경사하강법',
      explanation: '',
      quote: '',
      docId: 1,
      page: 1,
    );

    test('빈칸은 띄어쓰기·대소문자·조사를 무시한다', () {
      expect(cloze.grade('경사 하강법'), isTrue);
      expect(cloze.grade('경사하강법은'), isTrue);
      expect(cloze.grade('뉴턴법'), isFalse);
      expect(cloze.grade(''), isFalse);
    });

    test('보기를 섞어도 정답은 같은 보기를 가리킨다', () {
      const mcq = QuizQuestion(
        concept: 'c',
        type: QuizType.mcq,
        question: 'q',
        choices: ['정답', 'b', 'c', 'd'],
        answer: '0',
        explanation: '',
        quote: '',
        docId: 1,
        page: 1,
      );
      for (var seed = 0; seed < 5; seed++) {
        final s = mcq.shuffled(math.Random(seed));
        expect(s.choices[s.answerIndex], '정답');
        expect(s.grade(s.answerIndex), isTrue);
      }
    });
  });

  group('QuizMaker.prepare', () {
    test('없는 개념만 만들고 저장한다. 다음에는 모델을 부르지 않는다', () async {
      final doc = addDoc('강의', ['학습률이 너무 크면 발산한다']);
      final model = FakeModel([
        {
          'questions': [q('ox', yes: true, doc: doc.id)],
        },
      ]);
      final stages = <QuizStage>[];
      final maker = QuizMaker(
        model: model,
        appDb: appDb,
        engine: engine,
        store: store,
      );

      final first = await maker.prepare(
        const [QuizTarget('학습률')],
        [doc],
        onStage: (s, _) => stages.add(s),
      );
      expect(first.single.id, isNotNull);
      expect(stages, QuizStage.values);

      final again = await maker.prepare(const [QuizTarget('학습률')], [doc]);
      expect(again.single.quote, first.single.quote);
      expect(model.calls, 1);

      // 문서를 지우면 그 문서의 문제도 사라진다.
      appDb.db.execute('DELETE FROM document WHERE id = ?', [doc.id]);
      expect(store.quizItems(['학습률']), isEmpty);
    });

    test('키가 없고 저장된 문제도 없으면 안내한다', () async {
      final doc = addDoc('강의', ['학습률']);
      await expectLater(
        QuizMaker(
          model: null,
          appDb: appDb,
          engine: engine,
          store: store,
        ).prepare(const [QuizTarget('학습률')], [doc]),
        throwsA(isA<PipelineException>()),
      );
    });

    test('확인된 문제가 하나도 없으면 안내한다', () async {
      final doc = addDoc('강의', ['학습률이 너무 크면 발산한다']);
      await expectLater(
        QuizMaker(
          model: FakeModel([
            {
              'questions': [q('ox', yes: true, quote: '지어낸 문장', doc: doc.id)],
            },
          ]),
          appDb: appDb,
          engine: engine,
          store: store,
        ).prepare(const [QuizTarget('학습률')], [doc]),
        throwsA(isA<PipelineException>()),
      );
    });

    test('앞쪽 개념을 자료에서 못 찾으면 건너뛰고, 지워진 출처는 버린다', () async {
      final doc = addDoc('강의', ['학습률이 너무 크면 발산한다']);
      final model = FakeModel([
        {
          'questions': [q('ox', yes: true, doc: doc.id)],
        },
      ]);
      final out =
          await QuizMaker(
            model: model,
            appDb: appDb,
            engine: engine,
            store: store,
          ).prepare(
            [
              for (final c in ['양자역학', '상대성이론', '광합성작용', '세포분열', '화학결합'])
                QuizTarget(c),
              QuizTarget('학습률', docId: doc.id + 99, page: 3),
            ],
            [doc],
          );

      expect(out.single.concept, '학습률');
    });

    test('신고한 문제의 답은 점검 기록에서 되돌리고, 다시 답해도 오류가 없다', () {
      final doc = addDoc('강의', ['학습률']);
      final saved = QuizQuestion(
        concept: '학습률',
        type: QuizType.ox,
        question: 'q',
        answer: 'true',
        explanation: '',
        quote: '학습률',
        docId: doc.id,
        page: 1,
      );
      final item = saved.withId(store.saveQuizItem(saved));

      final before = store.checkOf('학습률');
      expect(before, isNull);
      store.answerQuiz(item, false);
      expect(store.checkOf('학습률'), isNotNull);
      store.deleteQuizItem(item.id!);
      store.restoreCheck('학습률', before);
      expect(store.checks(), isEmpty);

      // 이미 지운 문제를 가리켜도 기록은 남는다(외래 키 오류 없음).
      expect(() => store.answerQuiz(item, true), returnsNormally);

      // 이전 기록이 있으면 그 상태로 되돌린다.
      final prev = store.checkOf('학습률')!;
      store.answerQuiz(item, false);
      store.restoreCheck('학습률', prev);
      final now = store.checkOf('학습률')!;
      expect(now.state, prev.state);
      expect(now.box, prev.box);
      expect(now.dueAt, prev.dueAt);
    });

    test('문서를 지우면 점검 기록의 출처도 비운다', () {
      final doc = addDoc('강의', ['학습률']);
      store.recordQuizResult('학습률', true, docId: doc.id, page: 1);
      expect(store.checks().single.docId, doc.id);
      appDb.db.execute('DELETE FROM document WHERE id = ?', [doc.id]);
      expect(store.checks().single.docId, isNull);
      expect(store.checks().single.page, isNull);
    });

    test('답하면 이해도와 복습 일정이 바뀐다', () {
      final doc = addDoc('강의', ['학습률']);
      const item = QuizQuestion(
        concept: '학습률',
        type: QuizType.ox,
        question: 'q',
        answer: 'true',
        explanation: '',
        quote: '학습률',
        docId: 0,
        page: 1,
      );
      final saved = QuizQuestion(
        concept: item.concept,
        type: item.type,
        question: item.question,
        answer: item.answer,
        explanation: item.explanation,
        quote: item.quote,
        docId: doc.id,
        page: 1,
      );
      final withId = saved.withId(store.saveQuizItem(saved));
      final change = store.answerQuiz(withId, false);
      expect(change.after, Understanding.unknown);
      expect(store.checks().single.docId, doc.id);
    });
  });
}
