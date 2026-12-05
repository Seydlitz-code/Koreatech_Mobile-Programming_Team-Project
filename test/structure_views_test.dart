import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_search_app/ai/structure.dart';
import 'package:pdf_search_app/db.dart';
import 'package:pdf_search_app/store.dart';
import 'package:pdf_search_app/ui/structure/concept_map_view.dart';
import 'package:pdf_search_app/ui/structure/structure_view.dart';

Map<String, Object?> n(
  String id,
  String role, {
  String? parent,
  String? group,
  int order = 0,
  String status = 'none',
}) => {
  'id': id,
  'label': id,
  'role': role,
  'parent_id': parent,
  'group': group,
  'order': order,
  'status': status,
  'detail': '',
  'source_doc_id': null,
  'source_page': null,
  'quote': null,
};

KnowledgeStructure make(
  String kind,
  List<Map<String, Object?>> nodes, {
  List<Map<String, Object?>> metrics = const [],
}) => KnowledgeStructure.fromJson({
  'structure': kind,
  'title': 'T',
  'summary': '',
  'advice': null,
  'metrics': metrics,
  'nodes': nodes,
});

void main() {
  group('ConceptLayout', () {
    test('상위 / 동위+중앙 / 하위 / 세부 순으로 줄을 나눈다', () {
      final l = ConceptLayout.of(
        make('concept_map', [
          n('c', 'center'),
          n('p', 'parent'),
          n('s1', 'sibling', order: 1),
          n('s2', 'sibling', order: 2),
          n('k1', 'child', parent: 'c', order: 3),
          n('k2', 'child', parent: 'c', order: 4),
          n('g', 'child', parent: 'k2', order: 5),
        ]),
      );

      expect(l.rows.map((r) => r.map((x) => x.id).toList()).toList(), [
        ['p'],
        ['s1', 'c', 's2'],
        ['k1', 'k2'],
        ['g'],
      ]);
      expect(
        l.edges,
        containsAll([
          ('p', 'c', false),
          ('c', 's1', true),
          ('c', 'k1', false),
          ('k2', 'g', false),
        ]),
      );
    });

    test('중앙이 없으면 첫 노드를 중앙으로, 빈 줄은 만들지 않는다', () {
      final l = ConceptLayout.of(
        make('concept_map', [n('a', 'child'), n('b', 'child', parent: 'a')]),
      );

      expect(l.rows.map((r) => r.map((x) => x.id).toList()).toList(), [
        ['a'],
        ['b'],
      ]);
    });
  });

  group('구조 화면', () {
    late AppDb appDb;
    late AppStore store;

    setUp(() {
      appDb = AppDb.inMemory();
      store = AppStore(appDb);
    });
    tearDown(() => appDb.db.dispose());

    Widget wrap(KnowledgeStructure s) => MaterialApp(
      home: Scaffold(
        body: StructureView(
          structure: s,
          docs: const [],
          store: store,
          onOpenSource: (_, _, _) {},
          onAsk: (_) {},
        ),
      ),
    );

    testWidgets('트리는 문제·원인·해결 꼬리표를 붙인다', (tester) async {
      await tester.pumpWidget(
        wrap(
          make('tree', [
            n('화면 회전 시 값 사라짐', 'problem'),
            n('액티비티 재생성', 'cause', parent: '화면 회전 시 값 사라짐'),
            n('ViewModel 사용', 'solution', parent: '액티비티 재생성'),
          ]),
        ),
      );

      expect(find.text('문제'), findsOneWidget);
      expect(find.text('원인'), findsOneWidget);
      expect(find.text('해결'), findsOneWidget);
      expect(find.text('ViewModel 사용'), findsOneWidget);
    });

    testWidgets('계획표는 학점 막대, 재수강, 남은 학기를 나눠 보여 준다', (tester) async {
      await tester.pumpWidget(
        wrap(
          make(
            'plan',
            [
              n('이산수학', 'retake', group: '재수강', status: 'todo'),
              n('캡스톤디자인', 'course', group: '4학년 1학기', order: 1),
              n('머신러닝', 'course', group: '4학년 1학기', order: 2),
            ],
            metrics: [
              {'label': '전공', 'current': 54, 'required': 72},
            ],
          ),
        ),
      );

      expect(find.text('54 / 72'), findsOneWidget);
      expect(find.text('재수강 추천'), findsOneWidget);
      expect(find.text('4학년 1학기'), findsOneWidget);
      expect(find.text('머신러닝'), findsOneWidget);
      expect(find.text('재수강'), findsNothing); // 재수강 묶음은 학기 줄에 안 나온다
    });

    testWidgets('이수 내역의 F 과목은 로드맵에서 미이수로 표시한다', (tester) async {
      store.addCourse('이산 수학', grade: 'F');
      await tester.pumpWidget(
        wrap(
          make('roadmap', [
            n('이산수학', 'course', group: '1학년 1학기', status: 'done'),
          ]),
        ),
      );

      expect(find.text('미이수'), findsOneWidget);
      expect(find.text('이수'), findsNothing);
    });
  });
}
