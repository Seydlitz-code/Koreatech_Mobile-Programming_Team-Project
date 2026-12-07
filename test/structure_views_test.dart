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

  group('ConceptLayout 배치', () {
    const w = ConceptMapView.nodeW, h = ConceptMapView.nodeH;
    Rect rect(ConceptLayout l, String id) =>
        l.positions[id]! & const Size(w, h);

    // 중앙 c 아래 a, b; a 아래 a1~a3; a1 아래 x(깊이 3); b 아래 b1.
    final deep = make('concept_map', [
      n('c', 'center'),
      n('s', 'sibling'),
      n('a', 'child', parent: 'c', order: 1),
      n('b', 'child', parent: 'c', order: 2),
      n('a1', 'child', parent: 'a', order: 3),
      n('a2', 'child', parent: 'a', order: 4),
      n('a3', 'child', parent: 'a', order: 5),
      n('x', 'child', parent: 'a1', order: 6),
      n('b1', 'child', parent: 'b', order: 7),
    ]);

    test('깊이 제한 없이 내려가고, 겹치지 않고, 부모는 자식들 가운데 위에 온다', () {
      final l = ConceptLayout.of(deep);
      expect(l.depthOf['x'], 3);
      expect(l.rows.length, 4);
      final ids = l.positions.keys.toList();
      for (var i = 0; i < ids.length; i++) {
        for (var j = i + 1; j < ids.length; j++) {
          expect(
            rect(l, ids[i]).overlaps(rect(l, ids[j])),
            isFalse,
            reason: '${ids[i]} / ${ids[j]}',
          );
        }
      }
      double mid(String id) => rect(l, id).center.dx;
      expect(mid('a'), closeTo((mid('a1') + mid('a3')) / 2, 0.01));
      expect(mid('c'), closeTo((mid('a') + mid('b')) / 2, 0.01));
      // 지도 크기 안에 다 들어간다.
      for (final id in ids) {
        expect(
          (Offset.zero & l.size).inflate(0.5).contains(rect(l, id).bottomRight),
          isTrue,
        );
      }
    });

    test('접으면 하위 노드가 숨고 숨은 개수를 센다', () {
      final l = ConceptLayout.of(deep, collapsed: {'a'});
      expect(l.positions.keys, isNot(contains('a1')));
      expect(l.positions.keys, isNot(contains('x')));
      expect(l.hiddenCount['a'], 4);
      expect(l.hiddenIds('a').toSet(), {'a1', 'a2', 'a3', 'x'});
      expect(l.edges.where((e) => e.$1 == 'a'), isEmpty);
    });

    test('노드가 많을 때만 깊이 1 아래를 자동으로 접는다', () {
      expect(ConceptLayout.autoCollapse(deep), isEmpty);
      expect(ConceptLayout.autoCollapse(deep, threshold: 5), {'a', 'b', 'a1'});
    });

    test('순환하거나 모르는 부모를 가리키면 중앙에 붙인다', () {
      final l = ConceptLayout.of(
        make('concept_map', [
          n('c', 'center'),
          n('p', 'child', parent: 'q'),
          n('q', 'child', parent: 'p'),
          n('z', 'child', parent: 'nope'),
          n('self', 'child', parent: 'self'),
        ]),
      );
      expect(l.positions.length, 5);
      expect(l.depthOf['p'], 1);
      expect(l.depthOf['q'], 2);
      expect(l.depthOf['z'], 1);
      expect(l.depthOf['self'], 1);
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

    testWidgets('계획표 학점은 지금의 이수 내역으로 다시 계산한다', (tester) async {
      store.addCourse('자료구조', grade: 'A', credits: 3, category: '전공필수');
      store.addCourse('이산수학', grade: 'F', credits: 3, category: '전공필수');
      await tester.pumpWidget(
        wrap(
          make(
            'plan',
            [n('캡스톤디자인', 'course', group: '4학년 1학기')],
            metrics: [
              {'label': '전공', 'current': 0, 'required': 72},
            ],
          ),
        ),
      );

      expect(find.text('3 / 72'), findsOneWidget); // 저장된 0이 아니라 지금 값
    });

    testWidgets('좁은 화면에서도 개념 지도 머리글이 넘치지 않는다', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        wrap(
          make('concept_map', [
            n('c', 'center'),
            n('아주 긴 하위 개념 이름이 두 줄로 넘어가는 경우', 'child', parent: 'c'),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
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

    testWidgets('이수 내역의 NP 과목은 로드맵에서 미이수로 표시한다', (tester) async {
      store.addCourse('이산수학', grade: 'NP');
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

    testWidgets('재수강해서 한 번이라도 P로 통과하면 이수로 표시한다', (tester) async {
      store.addCourse('이산수학', grade: 'NP');
      store.addCourse('이산수학', grade: 'B+');
      await tester.pumpWidget(
        wrap(
          make('roadmap', [
            n('이산수학', 'course', group: '1학년 1학기', status: 'todo'),
          ]),
        ),
      );

      expect(find.text('이수'), findsOneWidget);
      expect(find.text('미이수'), findsNothing);
    });

    testWidgets('개념 지도는 + 꼬리표로 접힌 하위 개념을 펼친다', (tester) async {
      store.setUnderstanding('g2', Understanding.unknown);
      await tester.pumpWidget(
        wrap(
          make('concept_map', [
            n('c', 'center'),
            for (var i = 0; i < 4; i++) ...[
              n('k$i', 'child', parent: 'c', order: i * 10),
              n('g$i', 'child', parent: 'k$i', order: i * 10 + 1),
              n('h$i', 'child', parent: 'k$i', order: i * 10 + 2),
            ],
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('k2'), findsOneWidget);
      expect(find.text('g2'), findsNothing); // 13개라 깊이 1 아래를 접는다
      expect(find.text('+2'), findsNWidgets(4));
      await tester.tap(find.byKey(const ValueKey('toggle-k2')));
      await tester.pump();
      expect(find.text('g2'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('toggle-k2')),
          matching: find.byIcon(Icons.remove),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('맞춤'), findsOneWidget);
      expect(find.byTooltip('전체 화면'), findsOneWidget);
    });
  });
}
