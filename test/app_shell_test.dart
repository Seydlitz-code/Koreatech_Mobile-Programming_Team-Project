import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_search_app/ai/claude_client.dart';
import 'package:pdf_search_app/ai/provider.dart';
import 'package:pdf_search_app/db.dart';
import 'package:pdf_search_app/library.dart';
import 'package:pdf_search_app/search.dart';
import 'package:pdf_search_app/store.dart';
import 'package:pdf_search_app/ui/app_shell.dart';

/// 계획 → 구조 순서로 정해 둔 JSON을 돌려준다.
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

Map<String, Object?> n(
  String id,
  String label,
  String role, {
  String? parent,
  String? group,
  int order = 0,
  String status = 'none',
  int? doc,
  int? page,
  String? quote,
}) => {
  'id': id,
  'label': label,
  'role': role,
  'parent_id': parent,
  'group': group,
  'order': order,
  'status': status,
  'detail': '$label 설명',
  'source_doc_id': doc,
  'source_page': page,
  'quote': quote,
};

Map<String, Object?> plan(String intent, String structure) => {
  'intent': intent,
  'structure': structure,
  'title': '제목',
  'queries': ['학습률'],
  'use_course_records': structure == 'roadmap',
};

Map<String, Object?> flow(String title) => {
  'structure': 'flow',
  'title': title,
  'summary': '',
  'advice': null,
  'metrics': <Object?>[],
  'nodes': [
    n('a', 'onCreate', 'step', order: 0, doc: 1, page: 1, quote: '학습률'),
    n('b', 'onStart', 'step', order: 1),
  ],
};

void main() {
  late AppDb appDb;
  late AppStore store;
  FakeModel? model;
  AiProvider? usedProvider;

  setUp(() {
    appDb = AppDb.inMemory();
    store = AppStore(appDb);
    model = null;
    usedProvider = null;
  });
  tearDown(() => appDb.db.dispose());

  Widget app() => MaterialApp(
    home: AppShell(
      appDb: appDb,
      library: PdfLibrary(appDb, storageDir: Directory.systemTemp),
      engine: SearchEngine(appDb),
      store: store,
      modelFor: (provider, _) {
        usedProvider = provider;
        return model!;
      },
      verifyKey: (provider, key) async => key == 'good-key'
          ? const KeyCheck.ok()
          : const KeyCheck.fail('API 키가 올바르지 않습니다.'),
    ),
  );

  int addDoc(String title, List<String> pages, {int? indexed}) {
    appDb.db.execute(
      'INSERT INTO document (title, file_path, file_hash, page_count, indexed_pages) '
      'VALUES (?, ?, ?, ?, ?)',
      [title, '/x/$title.pdf', title, pages.length, indexed ?? pages.length],
    );
    final id = appDb.db.lastInsertRowId;
    for (var i = 0; i < pages.length; i++) {
      appDb.db.execute(
        'INSERT INTO chunk (doc_id, page_no, text, compact) VALUES (?, ?, ?, ?)',
        [id, i + 1, pages[i], AppDb.compact(pages[i])],
      );
    }
    return id;
  }

  Future<void> goTo(WidgetTester tester, String tab) async {
    await tester.tap(
      find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> ask(WidgetTester tester, String q) async {
    await tester.enterText(find.byType(TextField), q);
    await tester.pump();
    await tester.tap(find.byTooltip('질문하기'));
    await tester.pumpAndSettle();
  }

  group('홈과 질문', () {
    testWidgets('질문 입력창과 자주 하는 질문을 보여 준다', (tester) async {
      await tester.pumpWidget(app());

      expect(find.text('무엇이 궁금한가요?'), findsOneWidget);
      await tester.tap(find.text('경사하강법이 이해가 안 돼'));
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '경사하강법이 이해가 안 돼',
      );
      expect(find.textContaining('아직 등록된 자료가 없습니다'), findsOneWidget);
    });

    testWidgets('API 키가 없으면 설정으로 안내한다', (tester) async {
      await tester.pumpWidget(app());
      await ask(tester, '경사하강법?');

      expect(find.text('API 키가 필요합니다'), findsOneWidget);
      await tester.tap(find.text('설정 열기'));
      await tester.pumpAndSettle();

      // 틀린 키는 저장하지 않는다.
      await tester.enterText(find.byKey(const Key('apiKeyField')), 'bad-key');
      await tester.tap(find.text('적용하기'));
      await tester.pumpAndSettle();
      expect(find.text('API 키가 올바르지 않습니다.'), findsOneWidget);
      expect(store.apiKey, isNull);

      // OpenAI를 고르고 맞는 키를 넣으면 저장하고 제공자를 바꾼다.
      await tester.tap(find.text('OpenAI'));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('apiKeyField')), 'good-key');
      await tester.tap(find.text('적용하기'));
      await tester.pumpAndSettle();
      expect(find.text('키를 확인했습니다.'), findsOneWidget);
      expect(find.text('현재 사용 중: OpenAI (GPT)'), findsOneWidget);
      expect(store.provider, AiProvider.openai);
      expect(store.apiKey, 'good-key');
      expect(store.keyFor(AiProvider.anthropic), isNull);
    });

    testWidgets('질문은 설정에서 고른 제공자의 키로 처리한다', (tester) async {
      addDoc('강의', ['학습률']);
      store
        ..provider = AiProvider.openai
        ..apiKey = 'k';
      model = FakeModel([plan('process', 'flow'), flow('생명주기')]);
      await tester.pumpWidget(app());
      await ask(tester, '생명주기 순서');
      expect(usedProvider, AiProvider.openai);
      expect(find.text('생명주기'), findsOneWidget);
    });

    testWidgets('질문하면 개념 지도를 그리고 저장한다. 블록에서 자기 점검을 한다', (tester) async {
      final doc = addDoc('머신러닝', ['경사하강법에서 학습률이 너무 크면 발산한다']);
      store.apiKey = 'k';
      model = FakeModel([
        plan('concept', 'concept_map'),
        {
          'structure': 'concept_map',
          'title': '경사하강법',
          'summary': '기울기 반대 방향으로 이동',
          'advice': null,
          'metrics': <Object?>[],
          'nodes': [
            n('gd', '경사하강법', 'center'),
            n('opt', '최적화', 'parent'),
            n('ne', '정규방정식', 'sibling'),
            n(
              'lr',
              '학습률',
              'child',
              parent: 'gd',
              doc: doc,
              page: 1,
              quote: '학습률이 너무 크면 발산한다',
            ),
            n('mom', '모멘텀', 'child', parent: 'lr'),
          ],
        },
      ]);
      await tester.pumpWidget(app());
      await ask(tester, '경사하강법이 이해가 안 돼');

      expect(find.text('개념 지도'), findsOneWidget); // 앱바
      for (final t in ['경사하강법', '최적화', '정규방정식', '학습률', '모멘텀']) {
        expect(find.text(t), findsWidgets);
      }
      expect(store.maps().single.structure.title, '경사하강법');

      await tester.tap(find.text('학습률'));
      await tester.pumpAndSettle();
      expect(find.text('경사하강법의 하위 개념'), findsOneWidget);
      expect(find.textContaining('학습률이 너무 크면'), findsOneWidget);
      expect(find.text('근거: 머신러닝 1쪽'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('모르겠어요'),
        ),
      );
      await tester.pump();
      expect(store.understanding('학습률'), Understanding.unknown);

      // 시트를 닫고 홈으로 돌아와 점검 탭에서 확인
      Navigator.of(tester.element(find.text('경사하강법의 하위 개념'))).pop();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await goTo(tester, '점검');
      expect(find.text('1개 중 0개 이해'), findsOneWidget);
      expect(find.text('학습률'), findsOneWidget);
    });

    testWidgets('로드맵은 내 이수 내역으로 이수 여부를 표시한다', (tester) async {
      final doc = addDoc('대학요람', ['모바일 프로그래밍 선수과목은 자바 프로그래밍, 학습률']);
      store
        ..apiKey = 'k'
        ..addCourse('객체지향 프로그래밍', grade: 'A0');
      model = FakeModel([
        plan('prerequisite', 'roadmap'),
        {
          'structure': 'roadmap',
          'title': '모바일 프로그래밍까지',
          'summary': '',
          'advice': '자바 프로그래밍을 먼저 들으세요.',
          'metrics': <Object?>[],
          'nodes': [
            n('oop', '객체지향 프로그래밍', 'course', group: '1학년 2학기', order: 0),
            n(
              'java',
              '자바 프로그래밍',
              'course',
              group: '2학년 1학기',
              order: 1,
              status: 'todo',
              doc: doc,
              page: 1,
            ),
            n(
              'mob',
              '모바일 프로그래밍',
              'course',
              group: '3학년 1학기',
              order: 2,
              status: 'goal',
            ),
          ],
        },
      ]);
      await tester.pumpWidget(app());
      await ask(tester, '모바일 프로그래밍 선수과목?');

      expect(find.text('1학년 2학기'), findsOneWidget);
      expect(find.text('이수'), findsOneWidget); // 이수 내역에서 판단
      expect(find.text('미이수'), findsOneWidget);
      expect(find.text('목표'), findsOneWidget);
      expect(find.text('자바 프로그래밍을 먼저 들으세요.'), findsOneWidget);
    });

    testWidgets('같은 질문은 저장된 결과를 다시 쓰고, 새로 만들 수도 있다', (tester) async {
      addDoc('강의', ['학습률']);
      store.apiKey = 'k';
      model = FakeModel([plan('process', 'flow'), flow('처음 결과')]);
      await tester.pumpWidget(app());
      await ask(tester, '생명주기 순서');
      expect(find.text('처음 결과'), findsOneWidget);
      expect(find.text('원문 근거 확인 1 / 1'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await ask(tester, '생명주기  순서');
      expect(model!.calls, 2); // API를 다시 부르지 않았다
      expect(find.textContaining('같은 질문으로 만든 결과'), findsOneWidget);

      model!.replies.addAll([plan('process', 'flow'), flow('새 결과')]);
      await tester.tap(find.text('새로 만들기'));
      await tester.pumpAndSettle();
      expect(find.text('새 결과'), findsOneWidget);
      expect(find.textContaining('같은 질문으로 만든 결과'), findsNothing);
      expect(store.maps().map((m) => m.structure.title), ['새 결과']);
    });

    testWidgets('결과 화면에서 일반 RAG와 나란히 비교한다', (tester) async {
      addDoc('강의', ['생명주기 순서는 onCreate 다음 onStart, 학습률']);
      store.apiKey = 'k';
      model = FakeModel([
        plan('process', 'flow'),
        flow('생명주기'),
        {'answer': 'onCreate 다음에 onStart가 호출됩니다.'},
      ]);
      await tester.pumpWidget(app());
      await ask(tester, '생명주기 순서');
      await tester.tap(find.byTooltip('일반 RAG와 비교'));
      await tester.pumpAndSettle();

      expect(find.text('일반 RAG의 답'), findsOneWidget);
      expect(find.text('onCreate 다음에 onStart가 호출됩니다.'), findsOneWidget);
      expect(find.text('인용 1개 중 1개 원문 확인'), findsOneWidget);
      expect(find.text('흐름도 · 블록 2개'), findsOneWidget);
      expect(find.textContaining('참고한 원문: 강의 1쪽'), findsOneWidget);
    });

    testWidgets('결과 화면에서 근거 확인된 개념으로 퀴즈를 풀고 결과가 점검에 반영된다', (tester) async {
      addDoc('강의', ['학습률이 크면 발산']);
      store.apiKey = 'k';
      model = FakeModel([
        plan('process', 'flow'),
        flow('생명주기'),
        {
          'questions': [
            {
              'concept': 'onCreate',
              'type': 'ox',
              'question': '학습률이 크면 발산할 수 있다.',
              'choices': <String>[],
              'answer_index': null,
              'answer_bool': true,
              'answer_text': null,
              'explanation': '원문에 그렇게 나와요.',
              'source_doc_id': 1,
              'source_page': 1,
              'quote': '학습률이 크면 발산',
            },
          ],
        },
      ]);
      await tester.pumpWidget(app());
      await ask(tester, '생명주기 순서');
      await tester.tap(find.byTooltip('이 지도로 퀴즈'));
      await tester.pumpAndSettle();

      expect(find.text('지도 퀴즈'), findsOneWidget);
      expect(find.text('1 / 1'), findsOneWidget);
      final check = find.widgetWithText(FilledButton, '정답 확인');
      expect(tester.widget<FilledButton>(check).onPressed, isNull);
      await tester.tap(find.text('O'));
      await tester.pump();
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(find.text('정답이에요'), findsOneWidget);
      expect(find.text('원문에서 이 구절을 확인했습니다'), findsOneWidget);
      expect(find.text('근거: 강의 1쪽'), findsOneWidget);

      await tester.tap(find.text('결과 보기'));
      await tester.pumpAndSettle();
      expect(find.text('1문제 중 1개 정답'), findsOneWidget);
      expect(store.checks().single.source, 'quiz');
    });

    testWidgets('자료에서 못 찾으면 오류와 다시 시도 버튼을 보여 준다', (tester) async {
      addDoc('강의', ['전혀 다른 내용']);
      store.apiKey = 'k';
      model = FakeModel([plan('concept', 'concept_map')]);
      await tester.pumpWidget(app());
      await ask(tester, '경사하강법?');

      expect(find.textContaining('관련 내용을 찾지 못했습니다'), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
      expect(store.maps(), isEmpty);
    });

    testWidgets('저장된 지도는 지도 탭에서 다시 열고 지울 수 있다', (tester) async {
      store.apiKey = 'k';
      addDoc('강의', ['학습률']);
      model = FakeModel([
        plan('process', 'flow'),
        {
          'structure': 'flow',
          'title': '생명주기',
          'summary': '',
          'advice': null,
          'metrics': <Object?>[],
          'nodes': [
            n('a', 'onCreate', 'step', order: 0),
            n('b', 'onStart', 'step', order: 1),
          ],
        },
      ]);
      await tester.pumpWidget(app());
      await ask(tester, '생명주기 순서');
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('최근 만든 지도'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('최근 만든 지도'), findsOneWidget);
      await goTo(tester, '지도');
      expect(find.text('생명주기'), findsOneWidget);
      await tester.tap(find.text('생명주기'));
      await tester.pumpAndSettle();
      expect(find.text('onStart'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('삭제'));
      await tester.pumpAndSettle();
      expect(store.maps(), isEmpty);
    });
  });

  group('자료함과 검색', () {
    Future<void> search(WidgetTester tester, String query) async {
      await goTo(tester, '검색');
      await tester.enterText(find.byType(TextField), query);
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('자료함에 문서를 페이지 수와 함께 보여 준다', (tester) async {
      addDoc('학사안내', ['가', '나']);
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');

      expect(find.text('학사안내'), findsOneWidget);
      expect(find.text('2쪽'), findsOneWidget);
    });

    testWidgets('문서가 없으면 자료함에서 추가 버튼을 보여 준다', (tester) async {
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');

      expect(find.textContaining('등록된 문서가 없습니다.'), findsOneWidget);
      expect(find.text('PDF 추가'), findsOneWidget);
    });

    testWidgets('검색하면 문서와 쪽 번호가 있는 결과를 보여 준다', (tester) async {
      addDoc('학사안내', ['관계없는 내용', '이번 학기 공학 융합계열 학생은 실습실을 씁니다.']);
      await tester.pumpWidget(app());
      await search(tester, '융합 공학 계열');

      expect(find.text('학사안내'), findsOneWidget);
      expect(find.text('2쪽'), findsOneWidget);
      expect(
        find.textContaining('공학 융합계열', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('일치하는 페이지가 없으면 안내를 보여 준다', (tester) async {
      addDoc('학사안내', ['관계없는 내용']);
      await tester.pumpWidget(app());
      await search(tester, '없는단어');

      expect(find.textContaining('일치하는 페이지가 없어요'), findsOneWidget);
    });
  });
}
