// [파일] lib/ai/quiz.dart
// [역할] 개념 목록으로 복습 퀴즈를 준비한다. 저장된 문제를 먼저 쓰고, 없는 개념은 AI로 원문 근거 문제를 만들어
//        인용을 원문에서 확인한 것만 저장한다. 문제 모델·채점·퀴즈 프롬프트도 여기 있다. 퀴즈 화면이 쓴다.
import 'dart:math' as math;

import '../db.dart';
import '../library.dart';
import '../search.dart';
import '../store.dart';
import 'claude_client.dart';
import 'pipeline.dart';
import 'quotes.dart';

/// 문제 유형.
enum QuizType {
  mcq('4지선다'),
  ox('OX'),
  cloze('빈칸');

  /// [기능] 화면에 보일 유형 이름으로 문제 유형을 정의한다.
  const QuizType(this.label);
  final String label;
}

/// 원문 구절에 근거한 복습 문제 한 개.
class QuizQuestion {
  /// [기능] 개념·유형·문제·보기·정답·해설·근거 인용·출처(문서, 쪽)로 문제를 만든다.
  const QuizQuestion({
    this.id,
    required this.concept,
    required this.type,
    required this.question,
    this.choices = const [],
    required this.answer,
    required this.explanation,
    required this.quote,
    required this.docId,
    required this.page,
  });

  /// 저장된 문제의 id. 아직 저장 전이면 null.
  final int? id;
  final String concept;
  final QuizType type;
  final String question;

  /// 4지선다 보기.
  final List<String> choices;

  /// 정답. 4지선다는 보기 번호("0"~"3"), OX는 "true"/"false", 빈칸은 들어갈 말.
  final String answer;
  final String explanation;

  /// 정답을 확인할 수 있는 원문 구절(앱이 원문에서 확인한 것만 남는다).
  final String quote;
  final int docId;
  final int page;

  /// [기능] 4지선다 정답 문자열("0"~"3")을 정수 보기 번호로 바꿔 돌려준다.
  /// [UI/UX] 정답 보기에 표시를 하고 "n번 ○○" 정답 안내를 보여 줄 때 쓴다.
  /// [이전] shuffled(), grade(), _QuizPageState._answerInput(), _Feedback._answerText()
  /// [이후] 없음(값만 돌려준다)
  int get answerIndex => int.parse(answer);

  /// [기능] OX 정답 문자열이 "true"인지 돌려준다.
  /// [UI/UX] OX 문제의 정답 버튼 표시와 "O/X" 정답 안내에 쓴다.
  /// [이전] grade(), _QuizPageState._answerInput(), _Feedback._answerText()
  /// [이후] 없음(값만 돌려준다)
  bool get answerBool => answer == 'true';

  /// [기능] 저장소가 준 id를 붙인 같은 내용의 문제 사본을 돌려준다.
  /// [UI/UX] 저장된 문제로 표시되어 다음 퀴즈에서 API 호출 없이 다시 나온다.
  /// [이전] QuizMaker._make()
  /// [이후] QuizQuestion()
  QuizQuestion withId(int id) => QuizQuestion(
    id: id,
    concept: concept,
    type: type,
    question: question,
    choices: choices,
    answer: answer,
    explanation: explanation,
    quote: quote,
    docId: docId,
    page: page,
  );

  /// 보기 순서를 섞은 사본(답을 외우지 않게).
  /// [기능] 4지선다면 보기 순서를 무작위로 섞고 정답 번호를 새 위치로 고친 사본을, 아니면 자신을 돌려준다.
  /// [UI/UX] 같은 문제를 다시 풀 때 보기 위치가 바뀌어 위치로 답을 외울 수 없다.
  /// [이전] QuizMaker.prepare()
  /// [이후] answerIndex, QuizQuestion()
  QuizQuestion shuffled(math.Random random) {
    if (type != QuizType.mcq) return this;
    final order = [for (var i = 0; i < choices.length; i++) i]..shuffle(random);
    return QuizQuestion(
      id: id,
      concept: concept,
      type: type,
      question: question,
      choices: [for (final i in order) choices[i]],
      answer: '${order.indexOf(answerIndex)}',
      explanation: explanation,
      quote: quote,
      docId: docId,
      page: page,
    );
  }

  /// 채점. 빈칸은 띄어쓰기·대소문자·끝 조사를 무시한다.
  /// [기능] 사용자 응답(보기 번호/참거짓/입력 단어)을 유형에 맞게 정답과 비교해 맞았는지 돌려준다.
  /// [UI/UX] 확인 버튼을 누르면 정답/오답 피드백이 뜨고, 빈칸은 띄어쓰기·조사 차이를 봐준다.
  /// [이전] _QuizPageState._check()
  /// [이후] answerIndex, answerBool, _sameWord()
  bool grade(Object response) => switch (type) {
    QuizType.mcq => response == answerIndex,
    QuizType.ox => response == answerBool,
    QuizType.cloze when response is String => _sameWord(response, answer),
    QuizType.cloze => false,
  };

  /// [기능] 두 단어를 compact로 바꿔 같거나, 입력의 끝 조사를 뗀 형태(SearchEngine.stem)가 정답과 같은지 본다.
  /// [UI/UX] 빈칸 문제에서 "스택을"처럼 조사를 붙여 써도 정답으로 인정된다.
  /// [이전] grade()
  /// [이후] AppDb.compact(), SearchEngine.stem()
  static bool _sameWord(String a, String b) {
    final x = AppDb.compact(a), y = AppDb.compact(b);
    return x.isNotEmpty && (x == y || SearchEngine.stem(x) == y);
  }
}

/// 퀴즈로 낼 개념과, 알고 있으면 그 근거 쪽.
class QuizTarget {
  /// [기능] 개념 이름과 (알면) 근거 문서·쪽으로 퀴즈 대상을 만든다.
  const QuizTarget(this.label, {this.docId, this.page});

  /// [기능] 퀴즈로 낼 개념 이름.
  final String label;

  /// [기능] 근거 문서 id. 모르면 null.
  final int? docId;

  /// [기능] 근거 쪽 번호. 모르면 null.
  final int? page;
}

/// 퀴즈 준비 단계(화면에 보여 준다).
enum QuizStage {
  pick('개념 고르기'),
  find('원문 찾기'),
  make('문제 만들기'),
  verify('근거 확인');

  /// [기능] 화면에 보일 단계 이름으로 퀴즈 준비 단계를 정의한다.
  const QuizStage(this.label);
  final String label;
}

/// 저장된 문제를 먼저 쓰고, 없는 개념만 LLM으로 만든다. 만든 문제는 원문 구절을
/// 확인한 것만 남기고 저장한다(다시 풀 때 API를 부르지 않는다).
class QuizMaker {
  /// [기능] AI 모델(키가 없으면 null), DB, 검색 엔진, 저장소로 퀴즈 준비기를 만든다.
  QuizMaker({
    required this.model,
    required this.appDb,
    required this.engine,
    required this.store,
  });

  final JsonModel? model;
  final AppDb appDb;
  final SearchEngine engine;
  final AppStore store;

  static const maxConcepts = 5;
  static const maxQuestions = 8;
  static const maxPages = 12;

  /// [targets]의 문제를 모은다. [model]이 없고 저장된 문제도 없으면 예외.
  /// [기능] 개념을 고르고, 저장된 문제를 불러온 뒤 없는 개념만 AI로 만들어 합치고, 개념별로 골고루
  ///        최대 8문제를 보기 순서를 섞어 돌려준다.
  /// [UI/UX] 퀴즈 화면의 준비 단계(개념 고르기 → 원문 찾기 → 문제 만들기 → 근거 확인)가 onStage로 표시되고,
  ///        끝나면 문제 풀기가 시작된다. 문제가 없으면 이유가 안내된다.
  /// [이전] _AppShellState._quiz()의 load 콜백 → _QuizPageState._prepare()(widget.load)
  /// [이후] _pick(), AppStore.quizItems(), _make(), QuizQuestion.shuffled()
  Future<List<QuizQuestion>> prepare(
    List<QuizTarget> targets,
    List<PdfDoc> docs, {
    void Function(QuizStage stage, String detail)? onStage,
    math.Random? random,
  }) async {
    final rnd = random ?? math.Random();
    final picked = _pick(targets, docs);
    if (picked.isEmpty) throw PipelineException('퀴즈로 낼 개념이 없습니다.');
    onStage?.call(QuizStage.pick, picked.map((t) => t.label).join(' · '));

    final stored = store.quizItems([for (final t in picked) t.label]);
    final have = {for (final q in stored) AppDb.compact(q.concept)};
    final missing = [
      for (final t in picked)
        if (!have.contains(AppDb.compact(t.label))) t,
    ];

    final made = <QuizQuestion>[];
    if (missing.isNotEmpty) {
      if (model == null) {
        if (stored.isEmpty) {
          throw PipelineException('새 문제를 만들려면 설정에서 API 키를 입력해 주세요.');
        }
      } else {
        made.addAll(await _make(missing, docs, onStage));
      }
    }

    final all = [...stored, ...made];
    if (all.isEmpty) {
      throw PipelineException('자료에서 문제로 만들 근거를 찾지 못했습니다.');
    }
    // 개념마다 골고루, 최대 [maxQuestions]개.
    final byConcept = <String, List<QuizQuestion>>{};
    for (final q in all..shuffle(rnd)) {
      byConcept.putIfAbsent(AppDb.compact(q.concept), () => []).add(q);
    }
    final out = <QuizQuestion>[];
    for (var round = 0; out.length < maxQuestions; round++) {
      var added = false;
      for (final list in byConcept.values) {
        if (round < list.length && out.length < maxQuestions) {
          out.add(list[round].shuffled(rnd));
          added = true;
        }
      }
      if (!added) break;
    }
    return out;
  }

  /// 문제를 낼 수 있는 개념을 앞에서부터 [maxConcepts]개 고른다.
  /// 저장된 문제가 있거나 지금 있는 자료에서 찾히는 개념만 쓰고,
  /// 지워진 문서를 가리키는 출처는 버린다. 쓸 만한 게 없으면 앞의 것을 그대로 쓴다.
  /// [기능] 대상마다 저장된 문제가 있거나 현재 자료에서 검색되는지 확인해 최대 5개를 골라 돌려준다.
  /// [UI/UX] 자료에 없는 개념으로 빈 퀴즈가 나오지 않고, 준비 화면에 고른 개념 이름이 표시된다.
  /// [이전] prepare()
  /// [이후] AppStore.quizItems(), SearchEngine.search()
  List<QuizTarget> _pick(List<QuizTarget> targets, List<PdfDoc> docs) {
    final live = {for (final d in docs) d.id};
    final usable = <QuizTarget>[];
    for (final t in targets) {
      if (usable.length >= maxConcepts) break;
      final target = t.docId == null || live.contains(t.docId)
          ? t
          : QuizTarget(t.label);
      final ok =
          store.quizItems([t.label]).isNotEmpty ||
          engine
              .search(t.label, docId: target.docId, limit: 3)
              .any((h) => live.contains(h.docId));
      if (ok) usable.add(target);
    }
    return usable.isEmpty ? targets.take(maxConcepts).toList() : usable;
  }

  /// [기능] 대상 개념의 근거 쪽(지정 쪽 + 검색 상위 쪽, 최대 12곳)을 모아 원문과 함께 AI에 문제를 요청하고,
  ///        검증을 통과한 문제만 저장해 id를 붙여 돌려준다.
  /// [UI/UX] 준비 화면에 "n개 자료 m곳", "k문제 중 j개 원문 확인" 같은 진행 내용이 보인다.
  /// [이전] prepare()
  /// [이후] SearchEngine.search(), QuoteVerifier.pageText(), QuizPrompts.user(), JsonModel.complete(),
  ///        validate(), AppStore.saveQuizItem(), QuizQuestion.withId()
  Future<List<QuizQuestion>> _make(
    List<QuizTarget> targets,
    List<PdfDoc> docs,
    void Function(QuizStage, String)? onStage,
  ) async {
    final verifier = QuoteVerifier(appDb);
    final titles = {for (final d in docs) d.id: d.title};
    final pages = <(int, int)>{};
    for (final t in targets) {
      if (t.docId != null && t.page != null && titles.containsKey(t.docId)) {
        pages.add((t.docId!, t.page!));
      }
      for (final h in engine.search(t.label, docId: t.docId, limit: 2)) {
        if (titles.containsKey(h.docId)) pages.add((h.docId, h.pageNo));
      }
    }
    final chosen = pages.take(maxPages).toList();
    onStage?.call(
      QuizStage.find,
      '${{for (final p in chosen) p.$1}.length}개 자료 ${chosen.length}곳',
    );
    if (chosen.isEmpty) return const [];

    onStage?.call(QuizStage.make, '');
    final raw = await model!.complete(
      system: QuizPrompts.system,
      user: QuizPrompts.user(
        [for (final t in targets) t.label],
        [
          for (final (doc, page) in chosen)
            (doc, titles[doc]!, page, verifier.pageText(doc, page)),
        ],
      ),
      schema: QuizPrompts.schema,
      effort: 'low',
    );

    final valid = validate(raw, targets, chosen, verifier);
    onStage?.call(
      QuizStage.verify,
      '${(raw['questions'] as List?)?.length ?? 0}문제 중 ${valid.length}개 원문 확인',
    );
    return [for (final q in valid) q.withId(store.saveQuizItem(q))];
  }

  /// 형식이 맞고 인용이 원문에 있는 문제만 남긴다. 인용이 다른 후보 쪽에 있으면
  /// 출처를 고친다. 순수에 가까운 함수라 테스트할 수 있다.
  /// [기능] AI 응답의 문제마다 개념·유형·인용을 확인하고, 인용 위치를 원문에서 찾은 뒤 유형별 형식
  ///        (보기 4개, 참거짓, 빈칸 단어)을 검사해 통과한 QuizQuestion 목록을 돌려준다. 빈칸 문장은 인용에서 만든다.
  /// [UI/UX] 원문에 근거가 확인된 문제만 퀴즈에 나와, 해설의 인용을 눌러 실제 쪽을 볼 수 있다.
  /// [이전] _make()
  /// [이후] AppDb.compact(), QuoteVerifier.locate(), SearchEngine.matchRanges()
  static List<QuizQuestion> validate(
    Map<String, Object?> raw,
    List<QuizTarget> targets,
    List<(int, int)> candidates,
    QuoteVerifier verifier,
  ) {
    final labels = {for (final t in targets) AppDb.compact(t.label): t.label};
    final out = <QuizQuestion>[];
    for (final item in (raw['questions'] as List? ?? const [])) {
      if (item is! Map) continue;
      final j = item.cast<String, Object?>();
      final concept = labels[AppDb.compact('${j['concept'] ?? ''}')];
      final type = QuizType.values
          .where((t) => t.name == j['type'])
          .firstOrNull;
      final quote = (j['quote'] as String?)?.trim() ?? '';
      if (concept == null || type == null || quote.isEmpty) continue;

      final doc = (j['source_doc_id'] as num?)?.toInt();
      final page = (j['source_page'] as num?)?.toInt();
      final at = verifier.locate(
        quote,
        own: doc != null && page != null ? (doc, page) : null,
        candidates: candidates,
      );
      if (at == null) continue; // 원문에 없는 구절로 만든 문제는 내지 않는다.

      final explanation = (j['explanation'] as String?)?.trim() ?? '';
      final question = (j['question'] as String?)?.trim() ?? '';
      String? answer;
      var text = question;
      var choices = const <String>[];
      switch (type) {
        case QuizType.mcq:
          final c = [
            for (final x in (j['choices'] as List? ?? const []))
              if (x is String && x.trim().isNotEmpty) x.trim(),
          ];
          final idx = (j['answer_index'] as num?)?.toInt();
          if (question.isEmpty ||
              c.length != 4 ||
              c.toSet().length != 4 ||
              idx == null ||
              idx < 0 ||
              idx > 3) {
            continue;
          }
          choices = c;
          answer = '$idx';
        case QuizType.ox:
          final b = j['answer_bool'];
          if (question.isEmpty || b is! bool) continue;
          answer = '$b';
        case QuizType.cloze:
          // 빈칸 문장은 앱이 원문 구절에서 직접 만든다(근거가 가장 확실하다).
          final word = (j['answer_text'] as String?)?.trim() ?? '';
          final ranges = word.isEmpty
              ? const <(int, int)>[]
              : SearchEngine.matchRanges(quote, [AppDb.compact(word)]);
          if (ranges.isEmpty) continue;
          final (s, e) = ranges.first;
          text = '${quote.substring(0, s)}____${quote.substring(e)}';
          answer = quote.substring(s, e);
      }
      out.add(
        QuizQuestion(
          concept: concept,
          type: type,
          question: text,
          choices: choices,
          answer: answer,
          explanation: explanation,
          quote: quote,
          docId: at.$1,
          page: at.$2,
        ),
      );
    }
    return out;
  }
}

/// [클래스] 퀴즈 문제 생성에 쓰는 프롬프트 문구와 응답 JSON 스키마.
abstract final class QuizPrompts {
  /// [기능] 퀴즈 생성 시스템 프롬프트(유형별 규칙, 인용 필수).
  static const system = '''
너는 PDF 원문 조각만 근거로 대학생용 복습 문제를 만든다.
- 개념마다 1~2문제, 전체 최대 8문제. 유형은 mcq, ox, cloze를 섞는다.
- 모든 문제에 quote(원문에서 글자 그대로 옮긴 80자 이내 구절), source_doc_id, source_page를 넣는다.
  quote만 읽고도 정답을 확인할 수 있어야 한다. 원문에 없는 사실로 문제를 만들지 마라.
- mcq: question과 choices 4개, 정답 1개, 오답은 같은 범주의 그럴듯한 것. answer_index는 0~3.
- ox: question은 참/거짓을 가릴 평서문. answer_bool.
- cloze: answer_text는 quote 안에 그대로 있는 핵심 용어(2~10자). question은 null(앱이 만든다).
- 쓰지 않는 필드는 null, choices는 빈 배열.
- explanation: 왜 그런지 쉬운 말 한 문장.
- concept는 주어진 개념 이름을 그대로 쓴다.''';

  /// [기능] 개념 이름 목록과 쪽별 원문(문서 번호·제목·쪽 머리말)을 이어 퀴즈 생성 사용자 프롬프트를 만든다.
  /// [UI/UX] AI가 실제 쪽 원문만 보고 문제를 내게 해, 근거가 확실한 문제가 나온다.
  /// [이전] QuizMaker._make()
  /// [이후] 없음(값만 돌려준다)
  static String user(
    List<String> concepts,
    List<(int doc, String title, int page, String text)> pages,
  ) {
    final buf = StringBuffer()
      ..writeln('개념: ${concepts.join(', ')}')
      ..writeln()
      ..writeln('원문:');
    for (final (doc, title, page, text) in pages) {
      buf
        ..writeln('[문서 $doc · $title · $page쪽]')
        ..writeln(text.trim())
        ..writeln();
    }
    return buf.toString();
  }

  /// [기능] 퀴즈 생성 응답 JSON 스키마({questions: 문제 배열}).
  static final schema = <String, Object?>{
    'type': 'object',
    'additionalProperties': false,
    'required': ['questions'],
    'properties': {
      'questions': {
        'type': 'array',
        'items': {
          'type': 'object',
          'additionalProperties': false,
          'required': [
            'concept',
            'type',
            'question',
            'choices',
            'answer_index',
            'answer_bool',
            'answer_text',
            'explanation',
            'source_doc_id',
            'source_page',
            'quote',
          ],
          'properties': {
            'concept': {'type': 'string'},
            'type': {
              'type': 'string',
              'enum': [for (final t in QuizType.values) t.name],
            },
            'question': {
              'type': ['string', 'null'],
            },
            'choices': {
              'type': 'array',
              'items': {'type': 'string'},
            },
            'answer_index': {
              'type': ['integer', 'null'],
            },
            'answer_bool': {
              'type': ['boolean', 'null'],
            },
            'answer_text': {
              'type': ['string', 'null'],
            },
            'explanation': {'type': 'string'},
            'source_doc_id': {'type': 'integer'},
            'source_page': {'type': 'integer'},
            'quote': {'type': 'string'},
          },
        },
      },
    },
  };
}
