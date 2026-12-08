// [파일] lib/ai/pipeline.dart
// [역할] 질문 → (AI) 의도·구조·검색어 → (로컬) 문서 검색 → (AI) 근거 선별 → (AI) 지식 구조화 → 인용 검증으로
//        이어지는 AI 질문 처리 파이프라인과, 비교용 일반 RAG, 프롬프트 문구를 담는다. 질문 탭 결과 화면이 쓴다.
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

  /// [기능] 화면에 보일 단계 이름으로 단계를 정의한다.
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
  /// [기능] 현재 단계와 끝난 단계의 결과(계획, 찾은 수, 쓴 수, 선별 결과)로 진행 상황을 만든다.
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
  /// [기능] 1단계 결과(plan)가 없으면 true(아직 끝낸 단계 없음)를 돌려준다.
  /// [UI/UX] 실패 화면에서 "이어서 하기"를 보여 줄지 정한다.
  /// [이전] _ResultPageState.build()
  /// [이후] 없음(값만 돌려준다)
  bool get isEmpty => plan == null;

  /// 다음에 실행할 단계.
  /// [기능] 채워진 결과를 보고 다음에 할 단계(의도 분석/문서 검색/근거 선별/지식 구조화)를 돌려준다.
  /// [UI/UX] 실패 뒤 다시 시도할 때 어느 단계부터 이어지는지 화면에 표시된다.
  /// [이전] progress, _ResultPageState.build()
  /// [이후] 없음(값만 돌려준다)
  Stage get next => plan == null
      ? Stage.intent
      : candidates == null
      ? Stage.retrieve
      : excerpts == null
      ? Stage.rerank
      : Stage.structure;

  /// 지금까지의 진행 상황([next] 단계를 하는 중).
  /// [기능] next 단계와 저장된 결과로 Progress 객체를 만들어 돌려준다.
  /// [UI/UX] 다시 시도할 때 이미 끝낸 단계가 완료로 표시된 채 진행 화면이 시작된다.
  /// [이전] StructuredSearch.run(), _ResultPageState._run()
  /// [이후] next, Progress()
  Progress get progress => Progress(
    next,
    plan: plan,
    found: candidates?.length,
    kept: excerpts?.length,
    rerank: rerank,
  );
}

/// [클래스] 파이프라인·퀴즈 준비가 사용자에게 보여 줄 이유와 함께 멈출 때 던지는 예외.
class PipelineException implements Exception {
  /// [기능] 화면에 보일 메시지로 예외를 만든다.
  PipelineException(this.message);

  /// [기능] 화면에 그대로 보여 줄 안내 문구.
  final String message;

  /// [기능] 예외를 문자열로 바꾸면 메시지 그대로 돌려준다.
  @override
  String toString() => message;
}

/// 근거로 쓰는 원문 조각.
class Excerpt {
  /// [기능] 청크 id·문서 id·문서 제목·쪽·본문·검색 점수로 조각을 만든다.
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
  /// [기능] 모르는/아는 개념 이름 목록으로 만든다(기본은 둘 다 빈 목록).
  const LearnerContext({this.unknown = const [], this.known = const []});

  /// [기능] 학생이 모른다고 표시한 개념 이름.
  final List<String> unknown;

  /// [기능] 학생이 안다고 표시한 개념 이름.
  final List<String> known;

  /// [기능] 모르는/아는 개념을 각각 최대 몇 개까지 넣을지.
  static const maxEach = 8;

  /// [texts](질문과 근거 후보) 어딘가에 이름이 나오는 개념만 고른다.
  /// 관련 없는 개념이 프롬프트를 흐리지 않게 하기 위해서다.
  /// [기능] 자기 점검 목록에서 질문·근거 후보(compact)에 이름이 나오는 개념만 모름/앎으로 나눠 최대 8개씩 고른다.
  /// [UI/UX] 학생이 모른다고 표시한 개념은 결과에서 쉽게, 아는 개념은 짧게 설명된다.
  /// [이전] StructuredSearch.run()
  /// [이후] AppDb.compact(), CheckEntry.key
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

  /// [기능] 모르는/아는 개념이 하나도 없으면 true를 돌려준다.
  /// [UI/UX] 관련 개념이 없을 때 프롬프트에 빈 줄이 더 들어가지 않게 한다.
  /// [이전] Prompts.structureUser()
  /// [이후] 없음(값만 돌려준다)
  bool get isEmpty => unknown.isEmpty && known.isEmpty;
}

/// 비교용 일반 RAG의 결과: 질문 그대로 검색한 조각과 문장 답변.
class BaselineAnswer {
  /// [기능] 문장 답변과 그 근거 조각으로 결과를 만든다.
  const BaselineAnswer({required this.answer, required this.excerpts});

  /// [기능] AI가 쓴 문장 답변.
  final String answer;

  /// [기능] 답변에 넣은 원문 조각.
  final List<Excerpt> excerpts;
}

/// 질문 → (LLM) 의도·구조·검색어 → (로컬) 문서 검색 → (LLM) 구조화.
class StructuredSearch {
  /// [기능] AI 모델, DB, 검색 엔진, 저장소를 받아 파이프라인을 만든다.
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
  /// [기능] 질문과 문서 목록을 받아 의도·구조·검색어 생성 → 대상 확인 → 문서 검색 → 근거 선별 →
  ///        지식 구조화 → 인용 검증(계획표면 학점 계산)을 거쳐 KnowledgeStructure를 돌려준다.
  /// [UI/UX] 결과 화면의 단계 표시(의도 분석 … 시각화)가 onProgress로 차례로 갱신되고,
  ///        끝나면 개념 지도·트리 등 구조 화면이 그려진다. 실패하면 이유와 "이어서 하기"가 뜬다.
  /// [이전] _AppShellState._runner()가 만든 StructureRunner → _ResultPageState._run()(widget.run)
  /// [이후] JsonModel.complete(), SearchPlan.fromJson(), _mentionedIn(), retrieve(), LearnerContext.of(),
  ///        rerank(), Prompts.structureUser(), KnowledgeStructure.fromJson(), verifyQuotes(), courseMetrics()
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
  /// [기능] 대상 이름의 꼬리를 떼고 compact로 만들어, 고른 문서의 chunk.compact에 LIKE로 있는지 확인한다.
  /// [UI/UX] 자료에 없는 학과·과목을 물으면 엉뚱한 답 대신 "자료에서 찾지 못했습니다" 안내가 뜬다.
  /// [이전] run()
  /// [이후] AppDb.compact(), appDb.db.select(SELECT 1 FROM chunk ...)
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
  /// [기능] 후보 조각에 번호를 붙여 작은 모델에 보내고, 돌려받은 번호(keep)로 조각을 골라
  ///        최소 개수를 채운 뒤 (조각 목록, 선별 결과)를 돌려준다. 20초를 넘기면 점수 순으로 대신한다.
  /// [UI/UX] 진행 화면의 "근거 선별" 단계에 해당하며, 관련 높은 원문만 넣어 결과 품질과 속도를 높인다.
  /// [이전] run()
  /// [이후] JsonModel.complete(fast), Prompts.rerankUser()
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

  /// [기능] 질문 문장 그대로 검색한 상위 6개 조각을 AI에 넣어 문장 답변을 받아 BaselineAnswer로 돌려준다.
  /// [UI/UX] 비교 화면에서 구조화 결과 옆에 일반 RAG 방식의 문장 답변을 보여 준다.
  /// [이전] _AppShellState._compare()의 runBaseline 콜백 → _ComparePageState._start()
  /// [이후] retrieve(), Prompts.baselineUser(), JsonModel.complete()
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
  /// [기능] 고른 문서 안에서 검색어마다 SearchEngine.search를 돌려 청크별 최고 점수만 남기고,
  ///        점수 순 상위 [limit]개를 원문 텍스트가 붙은 Excerpt 목록으로 돌려준다.
  /// [UI/UX] 진행 화면의 "문서 검색" 단계로, 찾은 조각 수가 표시되고 결과의 근거가 된다.
  /// [이전] run(), runBaseline()
  /// [이후] SearchEngine.search(), _chunkText()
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
  /// [기능] 인용이 있는 노드마다 QuoteVerifier.locate로 원문 위치를 찾아 출처·확인 여부를 고친 구조를 돌려준다.
  /// [UI/UX] 노드에 "근거 확인/미확인" 표시가 붙고, 출처를 누르면 실제 인용이 있는 쪽으로 간다.
  /// [이전] run()
  /// [이후] QuoteVerifier.locate(), StructureNode.copyWith(), KnowledgeStructure.copyWith()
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

  /// [기능] chunk 테이블에서 id로 청크 본문을 읽어 돌려준다(없으면 빈 문자열).
  /// [UI/UX] AI에 넘길 근거 조각과 비교 화면의 근거 목록에 원문이 담기게 한다.
  /// [이전] retrieve()
  /// [이후] appDb.db.select(SELECT text FROM chunk WHERE id = ?)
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
/// [기능] 지표마다 통과한 과목의 학점을 영역 이름과 이수구분(compact)으로 맞춰 더해 current를 채운
///        Metric 목록(computed = true)을 돌려준다.
/// [UI/UX] 계획표의 "전공 54 / 72" 같은 학점 진행 막대가 AI 추측이 아닌 실제 이수 내역으로 그려진다.
/// [이전] StructuredSearch.run(), PlanView.build()
/// [이후] AppDb.compact(), CourseRecord.passed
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

/// [기능] 소수 부분이 없으면 정수로, 있으면 소수 그대로 숫자를 문자열로 바꾼다(3.0 → "3").
/// [UI/UX] 프롬프트에 학점이 "3.0학점" 대신 "3학점"처럼 자연스럽게 들어간다.
/// [이전] Prompts.structureUser()
/// [이후] 없음(값만 돌려준다)
String _num(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// 프롬프트. 처음부터 시각화할 구조를 정하고, 그 구조에 맞는 JSON만 받는다.
abstract final class Prompts {
  /// [기능] 1단계(의도·구조·검색어 결정) 시스템 프롬프트.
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

  /// [기능] 등록된 자료 목록(제목·쪽수)과 질문을 묶어 1단계 사용자 프롬프트 문자열을 만든다.
  /// [UI/UX] AI가 실제 등록된 자료에 맞는 검색어를 고르게 해 검색 결과가 정확해진다.
  /// [이전] StructuredSearch.run()
  /// [이후] 없음(값만 돌려준다)
  static String planUser(String question, List<PdfDoc> docs) {
    final list = docs.map((d) => '- ${d.title} (${d.pageCount}쪽)').join('\n');
    return '등록된 자료:\n$list\n\n질문: $question';
  }

  /// [기능] 지식 구조화 단계 시스템 프롬프트(공통 규칙과 구조별 규칙).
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

  /// [기능] 질문·구조·제목, 이수 내역, 학생이 모르는/아는 개념, 근거 조각(문서 번호·쪽 머리말)을
  ///        차례로 적어 구조화 단계 사용자 프롬프트를 만든다.
  /// [UI/UX] 학생 수준에 맞춘 설명과 이수 내역을 반영한 로드맵·계획표가 결과에 나오게 한다.
  /// [이전] StructuredSearch.run()
  /// [이후] _num(), LearnerContext.isEmpty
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

  /// [기능] 비교용 일반 RAG의 시스템 프롬프트.
  static const baselineSystem = '''
너는 PDF 원문 조각을 근거로 학생의 질문에 답한다.
원문 조각에 있는 내용만 써서 한국어 문장으로 답한다. 근거가 없으면 모른다고 답한다.''';

  /// [기능] 질문과 원문 조각(문서 제목·쪽 머리말)을 이어 일반 RAG 사용자 프롬프트를 만든다.
  /// [UI/UX] 비교 화면의 문장 답변이 같은 원문 조각만 근거로 쓰게 한다.
  /// [이전] StructuredSearch.runBaseline()
  /// [이후] 없음(값만 돌려준다)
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

  /// [기능] 일반 RAG 응답 JSON 스키마({answer: 문자열}).
  static final baselineSchema = <String, Object?>{
    'type': 'object',
    'additionalProperties': false,
    'required': ['answer'],
    'properties': {
      'answer': {'type': 'string'},
    },
  };

  // ---- 근거 선별 ----

  /// [기능] 근거 선별 단계 시스템 프롬프트.
  static const rerankSystem = '''
너는 학생 질문에 답하는 데 쓸 PDF 원문 조각을 고른다. 답을 쓰지 않는다.
- 질문과 만들 구조에 직접 필요한 조각만 최대 12개, 중요한 순서로 번호를 keep에 적는다.
- 정의, 설명, 표, 규정이 있는 조각을 우선하고 목차, 머리말, 같은 내용의 반복은 뺀다.
- 서로 다른 검색어가 가리키는 내용이 골고루 들어가게 한다.
- 학생이 모른다고 표시한 개념이 주어지면, 그 개념을 정의하는 조각을 포함한다.''';

  /// [기능] 질문·만들 구조·검색어·모르는 개념과 번호 붙인 후보 조각 목록으로 선별 프롬프트를 만든다.
  /// [UI/UX] AI가 번호로 조각을 고르게 해, 결과에 꼭 필요한 근거만 들어가게 한다.
  /// [이전] StructuredSearch.rerank()
  /// [이후] 없음(값만 돌려준다)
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

  /// [기능] 근거 선별 응답 JSON 스키마({keep: 정수 배열}).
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
