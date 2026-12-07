import '../db.dart';
import '../library.dart';
import '../search.dart';
import '../store.dart';
import 'claude_client.dart';
import 'quotes.dart';
import 'structure.dart';

/// 화면에 보여 주는 처리 단계. 기존 RAG(검색 → 답변)와 달리
/// 검색 전에 의도와 지식 구조를 먼저 정한다.
enum Stage {
  intent('의도 분석'),
  design('지식 구조 설계'),
  queries('검색 질의 생성'),
  retrieve('문서 검색'),
  rerank('근거 선별'),
  structure('지식 구조화'),
  render('시각화');

  const Stage(this.label);
  final String label;
}

/// 근거 선별 결과.
enum RerankOutcome {
  /// 후보가 적어 고르지 않고 모두 썼다.
  skipped,

  /// 작은 모델이 골랐다.
  selected,

  /// 선별 호출이 실패해 검색 점수 순으로 썼다.
  failed,
}

/// 진행 상황. [plan], [found], [kept]는 해당 단계가 끝난 뒤에 채워진다.
class Progress {
  const Progress(this.stage, {this.plan, this.found, this.kept, this.rerank});
  final Stage stage;
  final SearchPlan? plan;

  /// 검색으로 찾은 후보 조각 수.
  final int? found;

  /// 구조화에 넣은 조각 수.
  final int? kept;
  final RerankOutcome? rerank;
}

/// 한 질문을 처리하며 끝낸 단계의 결과. 중간에 실패하면 이것을 넘겨 다시 실행해
/// 끝낸 단계는 건너뛰고 실패한 단계부터 이어서 진행한다
/// (예: 앱이 백그라운드로 가며 연결이 끊겨 구조화 호출이 실패한 경우).
class RunCheckpoint {
  /// 1~3단계(의도 분석·구조 설계·검색 질의) 결과.
  SearchPlan? plan;

  /// 4단계(문서 검색) 결과.
  List<Excerpt>? candidates;

  /// 5단계(근거 선별) 결과.
  List<Excerpt>? excerpts;
  RerankOutcome? rerank;

  /// 끝낸 단계가 하나라도 있는지.
  bool get isEmpty => plan == null;

  /// 다음에 실행할 단계.
  Stage get next => plan == null
      ? Stage.intent
      : candidates == null
      ? Stage.retrieve
      : excerpts == null
      ? Stage.rerank
      : Stage.structure;

  /// 지금까지의 진행 상황([next] 단계를 하는 중).
  Progress get progress => Progress(
    next,
    plan: plan,
    found: candidates?.length,
    kept: excerpts?.length,
    rerank: rerank,
  );
}

class PipelineException implements Exception {
  PipelineException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 근거로 쓰는 원문 조각.
class Excerpt {
  const Excerpt({
    required this.chunkId,
    required this.docId,
    required this.docTitle,
    required this.page,
    required this.text,
    required this.score,
  });

  final int chunkId;
  final int docId;
  final String docTitle;
  final int page;
  final String text;
  final double score;
}

/// 학생의 자기 점검 중 이번 질문과 관련 있는 개념. 다음 답변의 설명 수준을 맞춘다.
class LearnerContext {
  const LearnerContext({this.unknown = const [], this.known = const []});

  final List<String> unknown;
  final List<String> known;

  static const maxEach = 8;

  /// [texts](질문과 근거 후보) 어딘가에 이름이 나오는 개념만 고른다.
  /// 관련 없는 개념이 프롬프트를 흐리지 않게 하기 위해서다.
  factory LearnerContext.of(List<CheckEntry> checks, List<String> texts) {
    final hay = texts.map(AppDb.compact).join(' ');
    final unknown = <String>[], known = <String>[];
    for (final c in checks) {
      final key = c.key;
      if (key.isEmpty || !hay.contains(key)) continue;
      final list = c.state == Understanding.unknown ? unknown : known;
      if (list.length < maxEach) list.add(c.label);
    }
    return LearnerContext(unknown: unknown, known: known);
  }

  bool get isEmpty => unknown.isEmpty && known.isEmpty;
}

/// 비교용 일반 RAG의 결과: 질문 그대로 검색한 조각과 문장 답변.
class BaselineAnswer {
  const BaselineAnswer({required this.answer, required this.excerpts});
  final String answer;
  final List<Excerpt> excerpts;
}

/// 질문 → (LLM) 의도·구조·검색어 → (로컬) 문서 검색 → (LLM) 구조화.
class StructuredSearch {
  StructuredSearch({
    required this.model,
    required this.appDb,
    required this.engine,
    required this.store,
  });

  final JsonModel model;
  final AppDb appDb;
  final SearchEngine engine;
  final AppStore store;

  /// 선별 없이 LLM에 넘길 원문 조각 수 상한. 후보가 이보다 많을 때만 선별한다.
  static const maxExcerpts = 14;

  /// 검색 후보 상한(검색어당 [perQuery]개).
  static const candidateLimit = 36;
  static const perQuery = 12;

  /// 선별에서 고를 최대 수와, 너무 적게 골랐을 때 채울 최소 수.
  static const rerankKeep = 12;
  static const rerankMin = 8;

  /// 선별 호출을 기다리는 시간. 넘으면 검색 점수 순으로 진행한다.
  static const rerankTimeout = Duration(seconds: 20);

  /// [checkpoint]를 주면 끝낸 단계의 결과를 거기에 남기고, 이미 남아 있는 단계는
  /// 다시 하지 않는다. 실패한 뒤 같은 [checkpoint]로 다시 부르면 실패한 단계부터 이어진다.
  Future<KnowledgeStructure> run(
    String question,
    List<PdfDoc> docs, {
    void Function(Progress)? onProgress,
    RunCheckpoint? checkpoint,
  }) async {
    final cp = checkpoint ?? RunCheckpoint();
    final searchable = docs.where((d) => d.indexedPages > 0).toList();
    if (searchable.isEmpty) {
      throw PipelineException('먼저 자료함에 PDF를 등록해 주세요.');
    }

    // 1~3. 의도 분석, 구조 설계, 검색 질의 생성(한 번의 호출)
    onProgress?.call(cp.progress);
    final plan = cp.plan ??= SearchPlan.fromJson(
      await model.complete(
        system: Prompts.planSystem,
        user: Prompts.planUser(question, searchable),
        schema: Schemas.plan,
        effort: 'low',
        fast: true, // 분류는 작은 모델로 충분하다
      ),
    );

    // 질문이 지목한 학과·과목이 자료 어디에도 없으면 다른 학과의 내용을 끌어다
    // 답을 만들게 되므로 여기서 멈춘다.
    if (!_mentionedIn(plan.subject, searchable)) {
      throw PipelineException(
        '등록한 자료에서 "${plan.subject}"을(를) 찾지 못했습니다. '
        '학과나 과목 이름을 확인하거나, 그 자료를 먼저 등록해 주세요.',
      );
    }

    // 4. 문서 검색(로컬, FTS5 색인). 넓게 찾고 다음 단계에서 고른다.
    if (cp.candidates == null) {
      onProgress?.call(Progress(Stage.retrieve, plan: plan));
      final found = retrieve(
        plan.queries,
        searchable,
        limit: candidateLimit,
        perQuery: perQuery,
        perWord: 5,
      );
      if (found.isEmpty) {
        throw PipelineException('등록한 자료에서 관련 내용을 찾지 못했습니다. 다른 표현으로 물어보세요.');
      }
      cp.candidates = found;
    }
    final candidates = cp.candidates!;

    // 5. 근거 선별(작은 모델). 실패해도 점수 순으로 진행한다.
    final learner = LearnerContext.of(store.checks(), [
      question,
      for (final c in candidates) c.text,
    ]);
    if (cp.excerpts == null) {
      onProgress?.call(
        Progress(Stage.rerank, plan: plan, found: candidates.length),
      );
      final (picked, outcome) = await rerank(
        question,
        plan,
        candidates,
        unknown: learner.unknown,
      );
      cp
        ..excerpts = picked
        ..rerank = outcome;
    }
    final excerpts = cp.excerpts!;
    final outcome = cp.rerank!;

    // 6. 지식 구조화
    onProgress?.call(
      Progress(
        Stage.structure,
        plan: plan,
        found: candidates.length,
        kept: excerpts.length,
        rerank: outcome,
      ),
    );
    final raw = await model.complete(
      system: Prompts.structureSystem,
      user: Prompts.structureUser(
        question,
        plan,
        excerpts,
        plan.useCourseRecords ? store.courses() : const [],
        learner: learner,
      ),
      schema: Schemas.structure,
      effort: 'medium',
    );
    KnowledgeStructure result;
    try {
      result = KnowledgeStructure.fromJson(raw);
    } on Object {
      throw PipelineException('결과를 정리하지 못했습니다. 다시 시도해 주세요.');
    }
    if (result.nodes.isEmpty) {
      throw PipelineException('자료에서 구조로 정리할 내용을 찾지 못했습니다.');
    }
    result = verifyQuotes(result, candidates);
    if (result.kind == StructureKind.plan) {
      result = result.copyWith(
        metrics: courseMetrics(result.metrics, store.courses()),
      );
    }

    onProgress?.call(
      Progress(
        Stage.render,
        plan: plan,
        found: candidates.length,
        kept: excerpts.length,
        rerank: outcome,
      ),
    );
    return result;
  }

  /// [subject]가 자료 중 하나라도 나오는지. "전공", "학과" 같은 꼬리는 떼고 본다
  /// ("전기공학전공" ↔ "전기공학"). 이름이 없거나 너무 짧으면 검사하지 않는다.
  bool _mentionedIn(String subject, List<PdfDoc> docs) {
    final stem = AppDb.compact(
      subject.trim().replaceFirst(RegExp(r'(학과|학부|전공)$'), ''),
    );
    if (stem.length < 2 || docs.isEmpty) return true;
    final ids = [for (final d in docs) d.id];
    final rows = appDb.db.select(
      'SELECT 1 FROM chunk WHERE doc_id IN (${List.filled(ids.length, '?').join(',')}) '
      'AND compact LIKE ? LIMIT 1',
      [...ids, '%$stem%'],
    );
    return rows.isNotEmpty;
  }

  /// 후보 중 질문과 구조에 필요한 조각을 작은 모델이 번호로 고른다.
  /// 후보가 [maxExcerpts] 이하면 부르지 않는다. 실패하거나 너무 적게 고르면
  /// 검색 점수 순 상위 [maxExcerpts]개를 쓴다. 이 함수는 예외를 던지지 않는다.
  Future<(List<Excerpt>, RerankOutcome)> rerank(
    String question,
    SearchPlan plan,
    List<Excerpt> candidates, {
    List<String> unknown = const [],
  }) async {
    if (candidates.length <= maxExcerpts) {
      return (candidates, RerankOutcome.skipped);
    }
    final fallback = (
      candidates.take(maxExcerpts).toList(),
      RerankOutcome.failed,
    );
    try {
      final raw = await model
          .complete(
            system: Prompts.rerankSystem,
            user: Prompts.rerankUser(question, plan, candidates, unknown),
            schema: Prompts.rerankSchema,
            effort: 'low',
            fast: true,
          )
          .timeout(rerankTimeout);
      final keep = <int>[];
      for (final v in (raw['keep'] as List? ?? const [])) {
        if (v is int && v >= 1 && v <= candidates.length && !keep.contains(v)) {
          keep.add(v);
        }
      }
      if (keep.length < 4) return fallback;
      final picked = [for (final k in keep.take(rerankKeep)) candidates[k - 1]];
      for (final c in candidates) {
        if (picked.length >= rerankMin) break;
        if (!picked.contains(c)) picked.add(c);
      }
      return (picked, RerankOutcome.selected);
    } on Object {
      return fallback;
    }
  }

  /// 비교용 일반 RAG: 질문 문장을 그대로 검색해 상위 [baselineExcerpts]개 조각을 넣고
  /// 문장으로 답한다. 의도 분석, 구조 설계, 검색어 생성, 인용 검증이 없다.
  static const baselineExcerpts = 6;

  Future<BaselineAnswer> runBaseline(String question, List<PdfDoc> docs) async {
    final searchable = docs.where((d) => d.indexedPages > 0).toList();
    if (searchable.isEmpty) {
      throw PipelineException('먼저 자료함에 PDF를 등록해 주세요.');
    }
    final excerpts = retrieve([question], searchable, limit: baselineExcerpts);
    if (excerpts.isEmpty) {
      throw PipelineException('질문 문장 그대로는 자료에서 관련 내용을 찾지 못했습니다.');
    }
    final raw = await model.complete(
      system: Prompts.baselineSystem,
      user: Prompts.baselineUser(question, excerpts),
      schema: Prompts.baselineSchema,
      effort: 'medium',
    );
    final answer = raw['answer'];
    if (answer is! String || answer.trim().isEmpty) {
      throw PipelineException('답변을 받지 못했습니다. 다시 시도해 주세요.');
    }
    return BaselineAnswer(answer: answer.trim(), excerpts: excerpts);
  }

  /// 검색어마다 기존 엔진으로 찾고, 청크 단위로 합쳐 점수 순으로 자른다.
  /// 여러 단어 검색어가 아무것도 못 찾으면 단어 하나씩 다시 찾는다.
  List<Excerpt> retrieve(
    List<String> queries,
    List<PdfDoc> docs, {
    int limit = maxExcerpts,
    int perQuery = 6,
    int perWord = 3,
  }) {
    final titles = {for (final d in docs) d.id: d.title};
    final best = <int, SearchHit>{};
    void add(List<SearchHit> hits) {
      for (final h in hits) {
        if (!titles.containsKey(h.docId)) continue;
        final cur = best[h.chunkId];
        if (cur == null || cur.score < h.score) best[h.chunkId] = h;
      }
    }

    // 고른 문서 안에서만 찾는다. 전체에서 찾은 뒤 거르면 범위 밖 결과가
    // 자리를 차지해 범위 안의 결과가 빠진다.
    final ids = titles.keys.toList();
    for (final q in queries) {
      final hits = engine.search(q, docIds: ids, limit: perQuery);
      if (hits.isNotEmpty) {
        add(hits);
        continue;
      }
      for (final word in q.split(RegExp(r'\s+'))) {
        if (word.length >= 2) {
          add(engine.search(word, docIds: ids, limit: perWord));
        }
      }
    }

    final top = best.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return [
      for (final h in top.take(limit))
        Excerpt(
          chunkId: h.chunkId,
          docId: h.docId,
          docTitle: titles[h.docId]!,
          page: h.pageNo,
          text: _chunkText(h.chunkId),
          score: h.score,
        ),
    ];
  }

  /// 인용문이 실제 원문에 있는지 확인한다(띄어쓰기·대소문자 무시).
  /// 노드가 가리킨 쪽에 없으면 다른 근거 조각의 쪽에서 찾아 출처를 고치고,
  /// 어디에도 없으면 "근거 미확인"으로 표시한다.
  KnowledgeStructure verifyQuotes(
    KnowledgeStructure s,
    List<Excerpt> excerpts,
  ) {
    final verifier = QuoteVerifier(appDb);
    final candidates = {for (final e in excerpts) (e.docId, e.page)};
    final nodes = <StructureNode>[];
    for (final n in s.nodes) {
      if (n.quote == null || AppDb.compact(n.quote!).isEmpty) {
        nodes.add(n);
        continue;
      }
      final found = verifier.locate(
        n.quote!,
        own: n.sourceDocId != null && n.sourcePage != null
            ? (n.sourceDocId!, n.sourcePage!)
            : null,
        candidates: candidates,
      );
      nodes.add(
        found == null
            ? n.copyWith(quoteVerified: false)
            : n.copyWith(
                sourceDocId: found.$1,
                sourcePage: found.$2,
                quoteVerified: true,
              ),
      );
    }
    return s.copyWith(nodes: nodes);
  }

  String _chunkText(int chunkId) {
    final rows = appDb.db.select('SELECT text FROM chunk WHERE id = ?', [
      chunkId,
    ]);
    return rows.isEmpty ? '' : rows.first['text'] as String;
  }
}

/// 졸업요건 영역별 이수 학점을 이수 내역에서 직접 더한다(LLM이 숫자를 지어내지 않게).
///
/// 영역 이름에 "총·전체·졸업"이 있으면 딴 학점 전부, 아니면 이수구분이 영역 이름으로
/// 시작하거나 영역 이름이 이수구분으로 시작하는 과목만 더한다
/// ("전공" ← 전공필수·전공선택, "전공필수" ← 전공필수).
List<Metric> courseMetrics(List<Metric> metrics, List<CourseRecord> courses) {
  final passed = courses.where((c) => c.passed).toList();
  return [
    for (final m in metrics)
      Metric(
        label: m.label,
        required: m.required,
        computed: true,
        current: () {
          final key = AppDb.compact(m.label);
          final all = RegExp('총|전체|졸업').hasMatch(key);
          var sum = 0.0;
          for (final c in passed) {
            final cat = AppDb.compact(c.category);
            if (all ||
                cat.isNotEmpty &&
                    (cat.startsWith(key) || key.startsWith(cat))) {
              sum += c.credits;
            }
          }
          return sum;
        }(),
      ),
  ];
}

String _num(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// 프롬프트. 처음부터 시각화할 구조를 정하고, 그 구조에 맞는 JSON만 받는다.
abstract final class Prompts {
  static const planSystem = '''
너는 대학생의 공부·학사 질문을 받아, 답을 어떤 지식 구조로 보여 줄지 정하는 역할을 한다.
답 자체를 쓰지 말고 아래 항목만 정한다.

intent와 structure는 다음 짝으로 고른다.
- concept(개념이 이해가 안 됨, 개념 사이 관계) → concept_map
- problem(오류, 문제 상황의 원인과 해결) → tree
- process(순서, 절차, 생명주기, 단계) → flow
- prerequisite(선수과목, 이 과목을 들으려면 무엇을 먼저) → roadmap
- plan(졸업요건, 남은 학기 수강 계획, 재수강) → plan

queries: 등록된 PDF에서 키워드로 찾을 검색어 3~6개.
- 검색은 띄어쓰기를 무시하고 단어가 모두 들어간 부분을 찾는다. 그러니 각 검색어는 1~2단어로 짧게 쓴다.
- 문서에 실제로 쓰였을 표현(과목명, 개념명, 표 제목, "선수과목", "졸업요건" 같은 말)을 쓴다.
- 학번이 나오면 그 연도를 검색어에 함께 넣는다(예: "2021 교육과정").

subject: 질문이 직접 이름을 댄 학과·전공·과목(예: "우주공학과", "자료구조"). 이름이 없으면 빈 문자열.
- 질문에 없는 이름을 추측해 넣지 마라.

use_course_records: 사용자가 이미 들은 과목이나 성적을 알아야 답할 수 있으면 true.
title: 결과 화면 제목. 15자 이내의 명사구.''';

  static String planUser(String question, List<PdfDoc> docs) {
    final list = docs.map((d) => '- ${d.title} (${d.pageCount}쪽)').join('\n');
    return '등록된 자료:\n$list\n\n질문: $question';
  }

  static const structureSystem = '''
너는 PDF 원문 조각을 근거로 학생의 질문에 대한 지식 구조를 JSON으로 만든다.
앱이 이 JSON을 그대로 그림으로 그리므로 문장으로 답하지 말고 노드로 나눈다.

공통 규칙
- structure는 요청받은 구조를 그대로 쓴다.
- label은 짧은 명사구(12자 이내), detail은 쉬운 말로 한두 문장.
- 근거가 된 조각이 있으면 source_doc_id, source_page에 그 조각 머리말의 문서 번호와 쪽을 넣고,
  quote에는 원문에서 그대로 옮긴 60자 이내 구절을 넣는다. 근거가 없으면 셋 다 null.
- 과목명, 학점, 학기, 규정 같은 사실은 원문 조각에 있는 것만 쓴다. 없으면 만들어 내지 말고 빼라.
- 원문 조각이 질문의 대상(학과, 과목, 개념)을 다루지 않으면 질문과 상관없는 내용으로 구조를 만들지 마라.
  이때 nodes는 빈 배열로 두고 summary에 "자료에서 질문과 관련된 내용을 찾지 못했습니다."라고 쓴다.
- id는 영문 소문자와 숫자로 짧게. parent_id는 같은 JSON 안의 id만 가리킨다.
- order는 0부터 보여 줄 순서대로. 쓰지 않는 문자열 필드는 null, status는 none.
- metrics는 plan에서만 쓰고 나머지는 빈 배열. advice는 학생이 다음에 할 일 한 문장, 없으면 null.

구조별 규칙
- concept_map: center 1개(질문의 핵심 개념). parent(상위 개념) 1~2개, parent_id 없음.
  sibling(같은 수준의 다른 방법·개념) 0~4개, parent_id 없음.
  child(하위 개념) 2~6개, parent_id는 center. child 아래 세부 개념은 role child, parent_id는 그 child, 각 2개 이내.
- tree: problem 1개(parent_id 없음). cause 2~5개(parent_id는 problem). solution은 각 cause 아래 1~3개.
- flow: step 3~10개, parent_id 없음, order는 실행 순서. detail에 그 단계에서 일어나는 일.
- roadmap: course 노드만. group은 개설 학기("1학년 1학기" 형식), order는 시간 순.
  질문한 과목은 status goal, 선수과목은 이수 내역에 있으면 done(F 제외) 없으면 todo,
  필수는 아니지만 알면 좋은 과목은 recommended.
- plan: metrics에 원문 졸업요건의 영역별 필요 학점(required).
  label은 이수구분 이름(전공필수, 전공선택, 교양필수, 교양선택 등) 또는 "졸업 총학점".
  current는 0으로 둔다. 앱이 학생의 이수 내역으로 직접 계산한다.
  F 또는 C+ 이하 과목은 role retake, group "재수강", detail에 이유와 추천 시기.
  남은 학기 추천 과목은 role course, group은 학기 이름, status todo.''';

  static String structureUser(
    String question,
    SearchPlan plan,
    List<Excerpt> excerpts,
    List<CourseRecord> courses, {
    LearnerContext learner = const LearnerContext(),
  }) {
    final buf = StringBuffer()
      ..writeln('질문: $question')
      ..writeln('구조: ${plan.kind.wire} (의도: ${plan.intent.label})')
      ..writeln('제목: ${plan.title}')
      ..writeln();
    if (courses.isNotEmpty) {
      buf.writeln('학생의 이수 내역:');
      for (final c in courses) {
        final extra = [
          c.grade.isNotEmpty ? c.grade : '수강 중',
          if (c.term.isNotEmpty) c.term,
          if (c.category.isNotEmpty) c.category,
          if (c.credits > 0) '${_num(c.credits)}학점',
        ].join(', ');
        buf.writeln('- ${c.name}${extra.isEmpty ? '' : ' ($extra)'}');
      }
      buf.writeln();
    } else if (plan.useCourseRecords) {
      buf
        ..writeln('학생의 이수 내역: 입력되지 않음. 이수 여부는 todo로 두고 advice에 이수 내역 입력을 권하라.')
        ..writeln();
    }
    if (learner.unknown.isNotEmpty) {
      buf
        ..writeln('학생이 모른다고 표시한 개념: ${learner.unknown.join(', ')}')
        ..writeln(
          '- 이 개념이 답에 필요하면 반드시 노드로 넣고, detail은 전문용어 없이 비유 하나를 들어 두 문장으로 쓴다.',
        )
        ..writeln('- 그 개념을 이해하는 데 먼저 필요한 개념이 원문에 있으면 함께 넣는다.');
    }
    if (learner.known.isNotEmpty) {
      buf
        ..writeln('학생이 안다고 표시한 개념: ${learner.known.join(', ')}')
        ..writeln('- 이 개념의 detail은 한 문장으로 짧게 쓴다.');
    }
    if (!learner.isEmpty) buf.writeln();
    buf.writeln('원문 조각:');
    for (final e in excerpts) {
      buf
        ..writeln('[문서 ${e.docId} · ${e.docTitle} · ${e.page}쪽]')
        ..writeln(e.text.trim())
        ..writeln();
    }
    return buf.toString();
  }

  // ---- 비교용 일반 RAG ----

  static const baselineSystem = '''
너는 PDF 원문 조각을 근거로 학생의 질문에 답한다.
원문 조각에 있는 내용만 써서 한국어 문장으로 답한다. 근거가 없으면 모른다고 답한다.''';

  static String baselineUser(String question, List<Excerpt> excerpts) {
    final buf = StringBuffer()
      ..writeln('질문: $question')
      ..writeln()
      ..writeln('원문 조각:');
    for (final e in excerpts) {
      buf
        ..writeln('[${e.docTitle} · ${e.page}쪽]')
        ..writeln(e.text.trim())
        ..writeln();
    }
    return buf.toString();
  }

  static final baselineSchema = <String, Object?>{
    'type': 'object',
    'additionalProperties': false,
    'required': ['answer'],
    'properties': {
      'answer': {'type': 'string'},
    },
  };

  // ---- 근거 선별 ----

  static const rerankSystem = '''
너는 학생 질문에 답하는 데 쓸 PDF 원문 조각을 고른다. 답을 쓰지 않는다.
- 질문과 만들 구조에 직접 필요한 조각만 최대 12개, 중요한 순서로 번호를 keep에 적는다.
- 정의, 설명, 표, 규정이 있는 조각을 우선하고 목차, 머리말, 같은 내용의 반복은 뺀다.
- 서로 다른 검색어가 가리키는 내용이 골고루 들어가게 한다.
- 학생이 모른다고 표시한 개념이 주어지면, 그 개념을 정의하는 조각을 포함한다.''';

  static String rerankUser(
    String question,
    SearchPlan plan,
    List<Excerpt> candidates,
    List<String> unknown,
  ) {
    final buf = StringBuffer()
      ..writeln('질문: $question')
      ..writeln('만들 구조: ${plan.kind.label}')
      ..writeln('검색어: ${plan.queries.join(', ')}');
    if (unknown.isNotEmpty) {
      buf.writeln('학생이 모른다고 표시한 개념: ${unknown.join(', ')}');
    }
    buf
      ..writeln()
      ..writeln('후보 조각:');
    for (var i = 0; i < candidates.length; i++) {
      final e = candidates[i];
      buf
        ..writeln('[${i + 1}] ${e.docTitle} · ${e.page}쪽')
        ..writeln(e.text.trim())
        ..writeln();
    }
    return buf.toString();
  }

  static final rerankSchema = <String, Object?>{
    'type': 'object',
    'additionalProperties': false,
    'required': ['keep'],
    'properties': {
      'keep': {
        'type': 'array',
        'items': {'type': 'integer'},
      },
    },
  };
}
