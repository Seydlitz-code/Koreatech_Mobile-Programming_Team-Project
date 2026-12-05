import '../db.dart';
import '../indexer.dart';
import '../library.dart';
import '../search.dart';
import '../store.dart';
import 'claude_client.dart';
import 'structure.dart';

/// 화면에 보여 주는 처리 단계. 기존 RAG(검색 → 답변)와 달리
/// 검색 전에 의도와 지식 구조를 먼저 정한다.
enum Stage {
  intent('의도 분석'),
  design('지식 구조 설계'),
  queries('검색 질의 생성'),
  retrieve('문서 검색'),
  structure('지식 구조화'),
  render('시각화');

  const Stage(this.label);
  final String label;
}

/// 진행 상황. [plan]과 [found]는 해당 단계가 끝난 뒤에 채워진다.
class Progress {
  const Progress(this.stage, {this.plan, this.found});
  final Stage stage;
  final SearchPlan? plan;
  final int? found;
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

  /// LLM에 넘길 원문 조각 수 상한.
  static const maxExcerpts = 14;

  Future<KnowledgeStructure> run(
    String question,
    List<PdfDoc> docs, {
    void Function(Progress)? onProgress,
  }) async {
    final searchable = docs.where((d) => d.indexedPages > 0).toList();
    if (searchable.isEmpty) {
      throw PipelineException('먼저 자료함에 PDF를 등록해 주세요.');
    }

    // 1~3. 의도 분석, 구조 설계, 검색 질의 생성(한 번의 호출)
    onProgress?.call(const Progress(Stage.intent));
    final plan = SearchPlan.fromJson(
      await model.complete(
        system: Prompts.planSystem,
        user: Prompts.planUser(question, searchable),
        schema: Schemas.plan,
        effort: 'low',
        fast: true, // 분류는 작은 모델로 충분하다
      ),
    );

    // 4. 문서 검색(로컬, 기존 검색 엔진)
    onProgress?.call(Progress(Stage.retrieve, plan: plan));
    final excerpts = retrieve(plan.queries, searchable);
    if (excerpts.isEmpty) {
      throw PipelineException('등록한 자료에서 관련 내용을 찾지 못했습니다. 다른 표현으로 물어보세요.');
    }

    // 5. 지식 구조화
    onProgress?.call(
      Progress(Stage.structure, plan: plan, found: excerpts.length),
    );
    final raw = await model.complete(
      system: Prompts.structureSystem,
      user: Prompts.structureUser(
        question,
        plan,
        excerpts,
        plan.useCourseRecords ? store.courses() : const [],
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
    result = verifyQuotes(result, excerpts);
    if (result.kind == StructureKind.plan) {
      result = result.copyWith(
        metrics: courseMetrics(result.metrics, store.courses()),
      );
    }

    onProgress?.call(
      Progress(Stage.render, plan: plan, found: excerpts.length),
    );
    return result;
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

    for (final q in queries) {
      final hits = engine.search(q, limit: 6);
      if (hits.isNotEmpty) {
        add(hits);
        continue;
      }
      for (final word in q.split(RegExp(r'\s+'))) {
        if (word.length >= 2) add(engine.search(word, limit: 3));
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
    final pages = <(int, int), String>{};
    String page(int doc, int no) =>
        pages.putIfAbsent((doc, no), () => _pageCompact(doc, no));

    final candidates = {for (final e in excerpts) (e.docId, e.page)};
    final nodes = <StructureNode>[];
    for (final n in s.nodes) {
      final q = n.quote == null ? '' : AppDb.compact(n.quote!);
      if (q.isEmpty) {
        nodes.add(n);
        continue;
      }
      final own = n.sourceDocId != null && n.sourcePage != null
          ? (n.sourceDocId!, n.sourcePage!)
          : null;
      if (own != null && page(own.$1, own.$2).contains(q)) {
        nodes.add(n.copyWith(quoteVerified: true));
        continue;
      }
      final moved = candidates
          .where((c) => c != own && page(c.$1, c.$2).contains(q))
          .firstOrNull;
      nodes.add(
        moved == null
            ? n.copyWith(quoteVerified: false)
            : n.copyWith(
                sourceDocId: moved.$1,
                sourcePage: moved.$2,
                quoteVerified: true,
              ),
      );
    }
    return s.copyWith(nodes: nodes);
  }

  /// 한 쪽의 청크를 겹침을 빼고 이어 붙인 compact 문자열.
  /// 인용이 청크 경계에 걸쳐 있어도 찾을 수 있다.
  String _pageCompact(int docId, int pageNo) {
    final rows = appDb.db.select(
      'SELECT text FROM chunk WHERE doc_id = ? AND page_no = ? ORDER BY id',
      [docId, pageNo],
    );
    final buf = StringBuffer();
    String? prev;
    for (final r in rows) {
      var t = r['text'] as String;
      const o = PdfIndexer.chunkOverlap;
      if (prev != null && prev.length > o) {
        final tail = prev.substring(prev.length - o);
        if (t.startsWith(tail)) t = t.substring(o);
      }
      buf.write(t);
      prev = r['text'] as String;
    }
    return AppDb.compact(buf.toString());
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
    List<CourseRecord> courses,
  ) {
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
}
