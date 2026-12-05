import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_search_app/ai/structure.dart';

Map<String, Object?> node(
  String id,
  String role, {
  String? parent,
  String? group,
  int order = 0,
  String status = 'none',
}) => {
  'id': id,
  'label': id.toUpperCase(),
  'role': role,
  'parent_id': parent,
  'group': group,
  'order': order,
  'status': status,
  'detail': '$id 설명',
  'source_doc_id': 1,
  'source_page': 3,
  'quote': '',
};

void main() {
  group('KnowledgeStructure.fromJson', () {
    test('노드와 수치를 읽고 빈 문자열은 null로 바꾼다', () {
      final s = KnowledgeStructure.fromJson({
        'structure': 'concept_map',
        'title': '경사하강법',
        'summary': '요약',
        'advice': ' ',
        'metrics': [
          {'label': '전공', 'current': 54, 'required': 72},
        ],
        'nodes': [node('gd', 'center'), node('lr', 'child', parent: 'gd')],
      });

      expect(s.kind, StructureKind.conceptMap);
      expect(s.advice, isNull);
      expect(s.nodes.first.quote, isNull);
      expect(s.metrics.single.ratio, closeTo(0.75, 1e-9));
      expect(s.childrenOf('gd').single.id, 'lr');
    });

    test('없는 부모나 자기 자신을 가리키는 parent_id는 최상위로 올린다', () {
      final s = KnowledgeStructure.fromJson({
        'structure': 'tree',
        'title': 't',
        'summary': '',
        'advice': null,
        'metrics': <Object?>[],
        'nodes': [
          node('a', 'problem'),
          node('b', 'cause', parent: 'zzz'),
          node('c', 'cause', parent: 'c'),
        ],
      });

      expect(s.childrenOf(null).map((n) => n.id), ['a', 'b', 'c']);
    });

    test('group은 order 순서대로 묶는다', () {
      final s = KnowledgeStructure.fromJson({
        'structure': 'roadmap',
        'title': 't',
        'summary': '',
        'advice': null,
        'metrics': <Object?>[],
        'nodes': [
          node('c', 'course', group: '2-1', order: 3),
          node('a', 'course', group: '1-1', order: 1),
          node('b', 'course', group: '1-1', order: 2, status: 'done'),
        ],
      });

      expect(s.groups.map((g) => g.$1), ['1-1', '2-1']);
      expect(s.groups.first.$2.map((n) => n.id), ['a', 'b']);
      expect(s.byId('b')!.status, NodeStatus.done);
    });

    test('toJson은 fromJson으로 되돌릴 수 있다', () {
      final s = KnowledgeStructure.fromJson({
        'structure': 'flow',
        'title': 't',
        'summary': 's',
        'advice': '먼저 할 일',
        'metrics': <Object?>[],
        'nodes': [node('a', 'step', order: 1)],
      });
      final back = KnowledgeStructure.fromJson(s.toJson());

      expect(back.toJson(), s.toJson());
    });

    test('모르는 구조 이름은 FormatException', () {
      expect(
        () => KnowledgeStructure.fromJson({
          'structure': 'pie',
          'title': '',
          'nodes': <Object?>[],
        }),
        throwsFormatException,
      );
    });
  });

  test('SearchPlan은 빈 검색어를 버린다', () {
    final p = SearchPlan.fromJson({
      'intent': 'prerequisite',
      'structure': 'roadmap',
      'title': '모바일 프로그래밍까지',
      'queries': ['모바일프로그래밍 선수과목', ' ', '자바프로그래밍'],
      'use_course_records': true,
    });

    expect(p.intent, Intent.prerequisite);
    expect(p.kind, StructureKind.roadmap);
    expect(p.queries, ['모바일프로그래밍 선수과목', '자바프로그래밍']);
    expect(p.useCourseRecords, isTrue);
  });

  test('스키마의 enum은 Dart enum과 같다', () {
    final props = Schemas.structure['properties'] as Map;
    final items = (props['nodes'] as Map)['items'] as Map;
    final roles = ((items['properties'] as Map)['role'] as Map)['enum'];

    expect(roles, [for (final r in NodeRole.values) r.name]);
    expect(
      (items['required'] as List).toSet(),
      (items['properties'] as Map).keys.toSet(),
    );
  });
}
