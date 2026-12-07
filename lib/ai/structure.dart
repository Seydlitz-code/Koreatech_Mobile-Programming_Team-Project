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

  const StructureKind(this.wire, this.label);
  final String wire;
  final String label;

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

  const NodeStatus(this.label);
  final String label;

  static NodeStatus parse(String s) => values.firstWhere(
    (v) => v.name == s,
    orElse: () => throw FormatException('알 수 없는 상태: $s'),
  );
}

class StructureNode {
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

  final String id;
  final String label;
  final NodeRole role;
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
  const Metric({
    required this.label,
    required this.current,
    required this.required,
    this.computed = false,
  });

  final String label;
  final double current;
  final double required;

  /// [current]를 LLM이 아니라 앱이 이수 내역으로 계산했는지.
  final bool computed;

  double get ratio =>
      required <= 0 ? 0 : (current / required).clamp(0, 1).toDouble();

  factory Metric.fromJson(Map<String, Object?> j) => Metric(
    label: j['label'] as String,
    current: (j['current'] as num).toDouble(),
    required: (j['required'] as num).toDouble(),
    computed: j['computed'] as bool? ?? false,
  );

  Map<String, Object?> toJson() => {
    'label': label,
    'current': current,
    'required': required,
    if (computed) 'computed': true,
  };
}

class KnowledgeStructure {
  const KnowledgeStructure({
    required this.kind,
    required this.title,
    required this.summary,
    required this.nodes,
    this.metrics = const [],
    this.advice,
  });

  final StructureKind kind;
  final String title;
  final String summary;
  final List<StructureNode> nodes;
  final List<Metric> metrics;

  /// "먼저 할 일" 같은 한 줄 조언.
  final String? advice;

  /// 인용이 있는 노드 중 원문에서 확인된 수와 전체 수.
  ({int verified, int total}) get quoteCheck {
    final quoted = nodes.where(
      (n) => n.quote != null && n.quoteVerified != null,
    );
    return (
      verified: quoted.where((n) => n.quoteVerified!).length,
      total: quoted.length,
    );
  }

  StructureNode? byId(String id) {
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  List<StructureNode> childrenOf(String? id) =>
      nodes.where((n) => n.parentId == id).toList()
        ..sort((a, b) => a.order.compareTo(b.order));

  List<StructureNode> withRole(NodeRole role) =>
      nodes.where((n) => n.role == role).toList()
        ..sort((a, b) => a.order.compareTo(b.order));

  /// 노드를 [order] 순으로 정렬한 사본.
  List<StructureNode> get ordered =>
      [...nodes]..sort((a, b) => a.order.compareTo(b.order));

  /// [StructureNode.group] 순서를 유지한 묶음. 묶음 순서는 그 안의 최소 order.
  List<(String, List<StructureNode>)> get groups {
    final map = <String, List<StructureNode>>{};
    for (final n in ordered) {
      map.putIfAbsent(n.group ?? '기타', () => []).add(n);
    }
    return [for (final e in map.entries) (e.key, e.value)];
  }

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

  Map<String, Object?> toJson() => {
    'structure': kind.wire,
    'title': title,
    'summary': summary,
    'nodes': [for (final n in nodes) n.toJson()],
    'metrics': [for (final m in metrics) m.toJson()],
    'advice': advice,
  };
}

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

  const Intent(this.label);
  final String label;

  static Intent parse(String s) => values.firstWhere(
    (v) => v.name == s,
    orElse: () => throw FormatException('알 수 없는 의도: $s'),
  );
}

/// 1단계(의도 분석 + 구조 설계 + 질의 생성) 결과.
class SearchPlan {
  const SearchPlan({
    required this.intent,
    required this.kind,
    required this.title,
    required this.queries,
    required this.useCourseRecords,
    this.subject = '',
  });

  final Intent intent;
  final StructureKind kind;
  final String title;

  /// 문서 검색에 쓸 짧은 검색어들.
  final List<String> queries;

  /// 사용자의 이수 내역이 필요한 질문인지.
  final bool useCourseRecords;

  /// 질문이 직접 지목한 학과·전공·과목 이름. 없으면 빈 문자열.
  /// 자료에 이 이름이 없으면 없는 내용을 만들지 않도록 검사한다.
  final String subject;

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
