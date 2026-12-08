// [파일] lib/ai/structure.dart
// [역할] AI가 돌려주는 "지식 구조"(노드·지표)와 검색 계획의 데이터 모델, JSON 변환,
//        structured outputs에 넣는 JSON 스키마를 정의한다. 결과 화면과 저장된 지도가 이 형식을 쓴다.
/// LLM이 돌려주는 "지식 구조"와 그 JSON 스키마.
///
/// 앱은 문장 대신 이 형식의 JSON을 받아서, [StructureKind]에 맞는 화면으로 그린다.
/// 스키마 하나로 다섯 가지 구조를 모두 표현한다(노드 + parent_id).
library;

/// 결과를 보여 줄 구조의 종류.
enum StructureKind {
  /// 개념 지도: 상위(parent) / 중앙(center) / 동위(sibling) / 하위(child)
  conceptMap('concept_map', '개념 지도'),

  /// 문제 → 원인 → 해결 트리
  tree('tree', '원인·해결 트리'),

  /// 단계 흐름도
  flow('flow', '흐름도'),

  /// 학기 순 이수 로드맵
  roadmap('roadmap', '이수 로드맵'),

  /// 학기별 수강 계획표
  plan('plan', '학기 계획표');

  /// [기능] JSON에 쓰는 이름과 화면 표시 이름으로 구조 종류를 정의한다.
  const StructureKind(this.wire, this.label);

  /// [기능] JSON·스키마에 쓰는 이름(예: concept_map).
  final String wire;

  /// [기능] 화면에 보이는 이름(예: 개념 지도).
  final String label;

  /// [기능] JSON의 구조 이름 문자열을 StructureKind로 바꾼다. 모르는 값이면 FormatException.
  /// [UI/UX] AI 결과를 개념 지도·트리·흐름도 등 맞는 화면으로 그리게 한다.
  /// [이전] KnowledgeStructure.fromJson(), SearchPlan.fromJson()
  /// [이후] 없음(값만 돌려준다)
  static StructureKind parse(String s) => values.firstWhere(
    (k) => k.wire == s,
    orElse: () => throw FormatException('알 수 없는 구조: $s'),
  );
}

/// 노드의 역할. 구조 종류마다 쓰는 값이 다르다.
enum NodeRole {
  center,
  parent,
  sibling,
  child,
  problem,
  cause,
  solution,
  step,
  course,
  retake,
  item;

  /// [기능] JSON의 역할 문자열을 NodeRole로 바꾼다. 모르는 값이면 FormatException.
  /// [UI/UX] 노드가 중심·원인·해결·과목 등 역할에 맞는 위치와 모양으로 그려지게 한다.
  /// [이전] StructureNode.fromJson()
  /// [이후] 없음(값만 돌려준다)
  static NodeRole parse(String s) => values.firstWhere(
    (r) => r.name == s,
    orElse: () => throw FormatException('알 수 없는 역할: $s'),
  );
}

/// 이수 상태(로드맵·계획표). 개념 노드는 [none].
enum NodeStatus {
  none(''),
  done('이수'),
  todo('미이수'),
  recommended('권장'),
  goal('목표');

  /// [기능] 화면에 보일 상태 이름으로 이수 상태를 정의한다.
  const NodeStatus(this.label);

  /// [기능] 화면에 보이는 상태 이름(예: 이수, 미이수).
  final String label;

  /// [기능] JSON의 상태 문자열을 NodeStatus로 바꾼다. 모르는 값이면 FormatException.
  /// [UI/UX] 로드맵·계획표의 과목 칩에 이수/미이수/권장/목표 표시가 붙게 한다.
  /// [이전] StructureNode.fromJson()
  /// [이후] 없음(값만 돌려준다)
  static NodeStatus parse(String s) => values.firstWhere(
    (v) => v.name == s,
    orElse: () => throw FormatException('알 수 없는 상태: $s'),
  );
}

/// [클래스] 지식 구조의 노드 하나(이름, 역할, 부모, 설명, 근거 문서·쪽·인용).
class StructureNode {
  /// [기능] 노드의 모든 값을 받아 만든다. 선택 값은 기본값(order 0, status none 등)을 쓴다.
  const StructureNode({
    required this.id,
    required this.label,
    required this.role,
    this.parentId,
    this.group,
    this.order = 0,
    this.status = NodeStatus.none,
    this.detail = '',
    this.sourceDocId,
    this.sourcePage,
    this.quote,
    this.quoteVerified,
  });

  /// [기능] 같은 구조 안에서 노드를 가리키는 짧은 id.
  final String id;

  /// [기능] 노드에 보이는 짧은 이름.
  final String label;

  /// [기능] 노드의 역할(중심, 원인, 과목 등).
  final NodeRole role;

  /// [기능] 부모 노드 id. 최상위면 null.
  final String? parentId;

  /// 묶음 이름. 로드맵·계획표에서는 학기("3학년 1학기", "여름 계절학기").
  final String? group;

  /// 같은 구조 안에서의 순서(흐름도 단계, 로드맵 학기 순).
  final int order;
  final NodeStatus status;

  /// 쉬운 한두 문장 설명.
  final String detail;

  /// 근거가 된 문서 id와 쪽(1부터). 근거가 없으면 null.
  final int? sourceDocId;
  final int? sourcePage;

  /// 원문에서 그대로 옮긴 짧은 인용.
  final String? quote;

  /// 앱이 [quote]를 실제 원문에서 찾았는지. 검사 전이거나 인용이 없으면 null.
  /// LLM 스키마에는 없고 앱이 채운다.
  final bool? quoteVerified;

  /// [기능] 출처 문서·쪽과 인용 확인 여부만 바꾼 새 노드를 돌려준다(나머지는 그대로).
  /// [UI/UX] 인용 검증 뒤 노드에 "근거 확인/미확인" 표시와 고쳐진 출처 쪽이 보이게 한다.
  /// [이전] StructuredSearch.verifyQuotes()
  /// [이후] StructureNode()
  StructureNode copyWith({
    int? sourceDocId,
    int? sourcePage,
    bool? quoteVerified,
  }) => StructureNode(
    id: id,
    label: label,
    role: role,
    parentId: parentId,
    group: group,
    order: order,
    status: status,
    detail: detail,
    sourceDocId: sourceDocId ?? this.sourceDocId,
    sourcePage: sourcePage ?? this.sourcePage,
    quote: quote,
    quoteVerified: quoteVerified ?? this.quoteVerified,
  );

  /// [기능] JSON 맵(snake_case 키)을 읽어 StructureNode를 만든다. 빈 문자열은 null로 본다.
  /// [UI/UX] AI 결과와 저장된 지도의 노드를 화면에 그릴 수 있는 객체로 바꾼다.
  /// [이전] KnowledgeStructure.fromJson()
  /// [이후] NodeRole.parse(), NodeStatus.parse(), _nonEmpty()
  factory StructureNode.fromJson(Map<String, Object?> j) => StructureNode(
    id: j['id'] as String,
    label: j['label'] as String,
    role: NodeRole.parse(j['role'] as String),
    parentId: _nonEmpty(j['parent_id']),
    group: _nonEmpty(j['group']),
    order: (j['order'] as num?)?.toInt() ?? 0,
    status: NodeStatus.parse((j['status'] as String?) ?? 'none'),
    detail: (j['detail'] as String?) ?? '',
    sourceDocId: (j['source_doc_id'] as num?)?.toInt(),
    sourcePage: (j['source_page'] as num?)?.toInt(),
    quote: _nonEmpty(j['quote']),
    quoteVerified: j['quote_verified'] as bool?,
  );

  /// [기능] 노드를 JSON 맵으로 바꾼다. quoteVerified는 값이 있을 때만 넣는다.
  /// [UI/UX] 결과 지도를 저장해 두었다가 다시 열 수 있게 한다.
  /// [이전] KnowledgeStructure.toJson(), KnowledgeStructure.fromJson()(부모 고칠 때)
  /// [이후] 없음(값만 돌려준다)
  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'role': role.name,
    'parent_id': parentId,
    'group': group,
    'order': order,
    'status': status.name,
    'detail': detail,
    'source_doc_id': sourceDocId,
    'source_page': sourcePage,
    'quote': quote,
    'quote_verified': ?quoteVerified,
  };
}

/// 학점 같은 진행 수치(계획표의 "전공 54 / 72").
class Metric {
  /// [기능] 영역 이름, 현재·필요 수치, 앱 계산 여부로 지표를 만든다.
  const Metric({
    required this.label,
    required this.current,
    required this.required,
    this.computed = false,
  });

  /// [기능] 영역 이름(예: 전공필수, 졸업 총학점).
  final String label;

  /// [기능] 지금까지 채운 수치(이수 학점).
  final double current;

  /// [기능] 채워야 하는 수치(필요 학점).
  final double required;

  /// [current]를 LLM이 아니라 앱이 이수 내역으로 계산했는지.
  final bool computed;

  /// [기능] current / required를 0~1로 잘라 돌려준다(required가 0 이하면 0).
  /// [UI/UX] 계획표의 학점 진행 막대가 얼마나 찼는지 정한다.
  /// [이전] PlanView.build()
  /// [이후] 없음(값만 돌려준다)
  double get ratio =>
      required <= 0 ? 0 : (current / required).clamp(0, 1).toDouble();

  /// [기능] JSON 맵을 읽어 Metric을 만든다(computed가 없으면 false).
  /// [UI/UX] AI 결과와 저장된 지도의 학점 지표를 화면에 그릴 수 있게 한다.
  /// [이전] KnowledgeStructure.fromJson()
  /// [이후] 없음(값만 돌려준다)
  factory Metric.fromJson(Map<String, Object?> j) => Metric(
    label: j['label'] as String,
    current: (j['current'] as num).toDouble(),
    required: (j['required'] as num).toDouble(),
    computed: j['computed'] as bool? ?? false,
  );

  /// [기능] 지표를 JSON 맵으로 바꾼다. computed는 true일 때만 넣는다.
  /// [UI/UX] 학점 지표가 들어간 결과 지도를 저장해 다시 열 수 있게 한다.
  /// [이전] KnowledgeStructure.toJson()
  /// [이후] 없음(값만 돌려준다)
  Map<String, Object?> toJson() => {
    'label': label,
    'current': current,
    'required': required,
    if (computed) 'computed': true,
  };
}

/// [클래스] AI가 만든 지식 구조 한 개(구조 종류, 제목, 요약, 노드 목록, 학점 지표, 조언).
class KnowledgeStructure {
  /// [기능] 구조 종류·제목·요약·노드와 선택 값(지표, 조언)으로 만든다.
  const KnowledgeStructure({
    required this.kind,
    required this.title,
    required this.summary,
    required this.nodes,
    this.metrics = const [],
    this.advice,
  });

  /// [기능] 어떤 화면으로 그릴지 정하는 구조 종류.
  final StructureKind kind;

  /// [기능] 결과 화면 제목.
  final String title;

  /// [기능] 결과 요약 문장.
  final String summary;

  /// [기능] 구조를 이루는 노드 목록.
  final List<StructureNode> nodes;

  /// [기능] 학점 진행 지표(계획표에서만 쓴다).
  final List<Metric> metrics;

  /// "먼저 할 일" 같은 한 줄 조언.
  final String? advice;

  /// 인용이 있는 노드 중 원문에서 확인된 수와 전체 수.
  /// [기능] 인용이 있고 검사된 노드를 세어 (확인된 수, 전체 수)를 돌려준다.
  /// [UI/UX] 결과·비교 화면에 "근거 n/m개 원문 확인" 같은 신뢰도 표시를 띄운다.
  /// [이전] _StructureViewState.build(), _ComparePageState.build()
  /// [이후] 없음(값만 돌려준다)
  ({int verified, int total}) get quoteCheck {
    final quoted = nodes.where(
      (n) => n.quote != null && n.quoteVerified != null,
    );
    return (
      verified: quoted.where((n) => n.quoteVerified!).length,
      total: quoted.length,
    );
  }

  /// [기능] id가 같은 노드를 찾아 돌려준다. 없으면 null.
  /// [UI/UX] 노드 상세 시트에서 "상위: ○○" 같은 관계 설명을 보여 줄 때 쓴다.
  /// [이전] _NodeSheetState._relation()
  /// [이후] 없음(값만 돌려준다)
  StructureNode? byId(String id) {
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  /// [기능] parentId가 [id]인 노드들을 order 순으로 정렬해 돌려준다(null이면 최상위 노드).
  /// [UI/UX] 원인·해결 트리에서 문제 → 원인 → 해결 가지를 차례로 그리게 한다.
  /// [이전] TreeView.build(), TreeView._branch()
  /// [이후] 없음(값만 돌려준다)
  List<StructureNode> childrenOf(String? id) =>
      nodes.where((n) => n.parentId == id).toList()
        ..sort((a, b) => a.order.compareTo(b.order));

  /// [기능] 역할이 [role]인 노드들을 order 순으로 정렬해 돌려준다.
  /// [UI/UX] 계획표의 "재수강 추천" 과목 카드 목록을 만든다.
  /// [이전] PlanView.build()
  /// [이후] 없음(값만 돌려준다)
  List<StructureNode> withRole(NodeRole role) =>
      nodes.where((n) => n.role == role).toList()
        ..sort((a, b) => a.order.compareTo(b.order));

  /// 노드를 [order] 순으로 정렬한 사본.
  /// [기능] 노드 목록을 복사해 order 오름차순으로 정렬해 돌려준다.
  /// [UI/UX] 흐름도의 단계가 실행 순서대로 위에서 아래로 그려지게 한다.
  /// [이전] FlowView.build(), ConceptLayout.of(), groups
  /// [이후] 없음(값만 돌려준다)
  List<StructureNode> get ordered =>
      [...nodes]..sort((a, b) => a.order.compareTo(b.order));

  /// [StructureNode.group] 순서를 유지한 묶음. 묶음 순서는 그 안의 최소 order.
  /// [기능] order 순 노드를 group 이름(없으면 "기타")별로 묶어 (이름, 노드 목록) 리스트로 돌려준다.
  /// [UI/UX] 로드맵·계획표에서 학기별 묶음(예: "3학년 1학기")으로 과목을 나눠 보여 준다.
  /// [이전] RoadmapView.build(), PlanView.build()
  /// [이후] ordered
  List<(String, List<StructureNode>)> get groups {
    final map = <String, List<StructureNode>>{};
    for (final n in ordered) {
      map.putIfAbsent(n.group ?? '기타', () => []).add(n);
    }
    return [for (final e in map.entries) (e.key, e.value)];
  }

  /// [기능] JSON 맵을 읽어 노드·지표를 만들고, 없는 부모(또는 자기 자신)를 가리키는 노드는 최상위로 올려
  ///        KnowledgeStructure를 돌려준다.
  /// [UI/UX] AI가 부모를 잘못 적어도 결과 화면이 깨지지 않고, 저장된 지도도 다시 열 수 있다.
  /// [이전] StructuredSearch.run(), AppStore.maps()
  /// [이후] StructureNode.fromJson(), StructureKind.parse(), Metric.fromJson(), _nonEmpty()
  factory KnowledgeStructure.fromJson(Map<String, Object?> j) {
    final nodes = [
      for (final n in (j['nodes'] as List).cast<Map<String, Object?>>())
        StructureNode.fromJson(n),
    ];
    // 존재하지 않는 부모를 가리키면 최상위로 올린다(LLM 실수 방어).
    final ids = {for (final n in nodes) n.id};
    final fixed = [
      for (final n in nodes)
        n.parentId == null || ids.contains(n.parentId) && n.parentId != n.id
            ? n
            : StructureNode.fromJson({...n.toJson(), 'parent_id': null}),
    ];
    return KnowledgeStructure(
      kind: StructureKind.parse(j['structure'] as String),
      title: j['title'] as String,
      summary: (j['summary'] as String?) ?? '',
      nodes: fixed,
      metrics: [
        for (final m
            in ((j['metrics'] as List?) ?? const [])
                .cast<Map<String, Object?>>())
          Metric.fromJson(m),
      ],
      advice: _nonEmpty(j['advice']),
    );
  }

  /// [기능] 노드 목록이나 지표만 바꾼 새 KnowledgeStructure를 돌려준다(나머지는 그대로).
  /// [UI/UX] 인용 검증 결과와 앱이 계산한 학점이 반영된 구조가 화면에 그려진다.
  /// [이전] StructuredSearch.run(), StructuredSearch.verifyQuotes()
  /// [이후] KnowledgeStructure()
  KnowledgeStructure copyWith({
    List<StructureNode>? nodes,
    List<Metric>? metrics,
  }) => KnowledgeStructure(
    kind: kind,
    title: title,
    summary: summary,
    nodes: nodes ?? this.nodes,
    metrics: metrics ?? this.metrics,
    advice: advice,
  );

  /// [기능] 구조 전체(노드·지표 포함)를 JSON 맵으로 바꾼다.
  /// [UI/UX] 결과 지도를 저장해 지도 탭에서 다시 열 수 있게 한다.
  /// [이전] AppStore.saveMap()
  /// [이후] StructureNode.toJson(), Metric.toJson()
  Map<String, Object?> toJson() => {
    'structure': kind.wire,
    'title': title,
    'summary': summary,
    'nodes': [for (final n in nodes) n.toJson()],
    'metrics': [for (final m in metrics) m.toJson()],
    'advice': advice,
  };
}

/// [기능] 값이 문자열이면 앞뒤 공백을 떼어 돌려주고, 비었거나 문자열이 아니면 null을 돌려준다.
/// [UI/UX] AI가 빈 문자열로 채운 칸이 화면에 빈 항목으로 보이지 않게 한다.
/// [이전] StructureNode.fromJson(), KnowledgeStructure.fromJson()
/// [이후] 없음(값만 돌려준다)
String? _nonEmpty(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}

/// 질문 의도.
enum Intent {
  concept('개념 이해'),
  problem('문제 해결'),
  process('절차·흐름'),
  prerequisite('선수과목·이수 경로'),
  plan('졸업·수강 계획');

  /// [기능] 화면 표시 이름으로 질문 의도를 정의한다.
  const Intent(this.label);

  /// [기능] 화면·프롬프트에 쓰는 의도 이름(예: 개념 이해).
  final String label;

  /// [기능] JSON의 의도 문자열을 Intent로 바꾼다. 모르는 값이면 FormatException.
  /// [UI/UX] 처리 단계 화면에 "의도: 개념 이해" 같은 분석 결과가 보이게 한다.
  /// [이전] SearchPlan.fromJson()
  /// [이후] 없음(값만 돌려준다)
  static Intent parse(String s) => values.firstWhere(
    (v) => v.name == s,
    orElse: () => throw FormatException('알 수 없는 의도: $s'),
  );
}

/// 1단계(의도 분석 + 구조 설계 + 질의 생성) 결과.
class SearchPlan {
  /// [기능] 의도·구조 종류·제목·검색어·이수 내역 필요 여부·지목 대상으로 계획을 만든다.
  const SearchPlan({
    required this.intent,
    required this.kind,
    required this.title,
    required this.queries,
    required this.useCourseRecords,
    this.subject = '',
  });

  /// [기능] 분석된 질문 의도.
  final Intent intent;

  /// [기능] 결과를 그릴 구조 종류.
  final StructureKind kind;

  /// [기능] 결과 화면 제목.
  final String title;

  /// 문서 검색에 쓸 짧은 검색어들.
  final List<String> queries;

  /// 사용자의 이수 내역이 필요한 질문인지.
  final bool useCourseRecords;

  /// 질문이 직접 지목한 학과·전공·과목 이름. 없으면 빈 문자열.
  /// 자료에 이 이름이 없으면 없는 내용을 만들지 않도록 검사한다.
  final String subject;

  /// [기능] 1단계 AI 응답 JSON을 읽어 SearchPlan을 만든다. 빈 검색어는 버리고 앞뒤 공백을 뗀다.
  /// [UI/UX] 처리 단계 화면에 의도·구조·검색어가 표시되고, 다음 단계 문서 검색에 쓰인다.
  /// [이전] StructuredSearch.run()
  /// [이후] Intent.parse(), StructureKind.parse()
  factory SearchPlan.fromJson(Map<String, Object?> j) => SearchPlan(
    intent: Intent.parse(j['intent'] as String),
    kind: StructureKind.parse(j['structure'] as String),
    title: j['title'] as String,
    queries: [
      for (final q in (j['queries'] as List).cast<String>())
        if (q.trim().isNotEmpty) q.trim(),
    ],
    useCourseRecords: j['use_course_records'] as bool? ?? false,
    subject: (j['subject'] as String? ?? '').trim(),
  );
}

/// structured outputs(`output_config.format`)에 넣는 스키마.
abstract final class Schemas {
  /// [기능] 1단계(의도·구조·검색어) 응답 JSON 스키마. StructuredSearch.run()이 쓴다.
  static final plan = <String, Object?>{
    'type': 'object',
    'additionalProperties': false,
    'required': [
      'intent',
      'structure',
      'title',
      'queries',
      'use_course_records',
      'subject',
    ],
    'properties': {
      'intent': {
        'type': 'string',
        'enum': [for (final i in Intent.values) i.name],
      },
      'subject': {'type': 'string'},
      'structure': {
        'type': 'string',
        'enum': [for (final k in StructureKind.values) k.wire],
      },
      'title': {'type': 'string'},
      'queries': {
        'type': 'array',
        'items': {'type': 'string'},
      },
      'use_course_records': {'type': 'boolean'},
    },
  };

  /// [기능] 지식 구조화 응답 JSON 스키마. StructuredSearch.run()이 쓴다.
  static final structure = <String, Object?>{
    'type': 'object',
    'additionalProperties': false,
    'required': ['structure', 'title', 'summary', 'nodes', 'metrics', 'advice'],
    'properties': {
      'structure': {
        'type': 'string',
        'enum': [for (final k in StructureKind.values) k.wire],
      },
      'title': {'type': 'string'},
      'summary': {'type': 'string'},
      'advice': {
        'type': ['string', 'null'],
      },
      'metrics': {
        'type': 'array',
        'items': {
          'type': 'object',
          'additionalProperties': false,
          'required': ['label', 'current', 'required'],
          'properties': {
            'label': {'type': 'string'},
            'current': {'type': 'number'},
            'required': {'type': 'number'},
          },
        },
      },
      'nodes': {
        'type': 'array',
        'items': {
          'type': 'object',
          'additionalProperties': false,
          'required': [
            'id',
            'label',
            'role',
            'parent_id',
            'group',
            'order',
            'status',
            'detail',
            'source_doc_id',
            'source_page',
            'quote',
          ],
          'properties': {
            'id': {'type': 'string'},
            'label': {'type': 'string'},
            'role': {
              'type': 'string',
              'enum': [for (final r in NodeRole.values) r.name],
            },
            'parent_id': {
              'type': ['string', 'null'],
            },
            'group': {
              'type': ['string', 'null'],
            },
            'order': {'type': 'integer'},
            'status': {
              'type': 'string',
              'enum': [for (final s in NodeStatus.values) s.name],
            },
            'detail': {'type': 'string'},
            'source_doc_id': {
              'type': ['integer', 'null'],
            },
            'source_page': {
              'type': ['integer', 'null'],
            },
            'quote': {
              'type': ['string', 'null'],
            },
          },
        },
      },
    },
  };
}
