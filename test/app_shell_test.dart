import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf_search_app/ai/claude_client.dart';
import 'package:pdf_search_app/ai/provider.dart';
import 'package:pdf_search_app/db.dart';
import 'package:pdf_search_app/handbook_seeder.dart';
import 'package:pdf_search_app/indexer.dart';
import 'package:pdf_search_app/library.dart';
import 'package:pdf_search_app/search.dart';
import 'package:pdf_search_app/store.dart';
import 'package:pdf_search_app/ui/app_shell.dart';
import 'package:pdf_search_app/ui/common.dart';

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

/// 정해 둔 응답을 순서대로 돌려준다. 예외가 들어 있으면 그 차례에 던진다.
/// [gateAt]번째 호출은 [gate]가 끝날 때까지 기다린다(호출 중 백그라운드 전환 흉내).
class ScriptedModel implements JsonModel {
  ScriptedModel(this.script, {this.gateAt, this.gate});
  final List<Object> script;
  final int? gateAt;
  final Completer<void>? gate;
  var calls = 0;

  /// 호출마다 받은 사용자 프롬프트.
  final users = <String>[];

  @override
  Future<Map<String, Object?>> complete({
    required String system,
    required String user,
    required Map<String, Object?> schema,
    required String effort,
    bool fast = false,
  }) async {
    final i = calls++;
    users.add(user);
    if (i == gateAt) await gate!.future;
    final next = script[i];
    if (next is Exception) throw next;
    return next as Map<String, Object?>;
  }
}

/// 파일을 건드리지 않고 한 권을 넣는 흉내만 낸다. [finish]를 끝내야 색인이 끝난다.
class FakeSeeder extends HandbookSeeder {
  FakeSeeder(this.appDb, PdfLibrary library, AppStore store)
    : super(
        library: library,
        store: store,
        load: (_) async => ByteData(0),
        handbooks: const [BundledHandbook(2026)],
      );

  final AppDb appDb;
  final finish = Completer<void>();
  var seeded = false;

  @override
  List<BundledHandbook> pending() => seeded ? const [] : handbooks;

  @override
  List<BundledHandbook> deleted() => const [];

  @override
  Future<int> run({
    void Function(BundledHandbook handbook, int index, int count)? onStart,
    ProgressCallback? onProgress,
  }) async {
    final h = handbooks.single;
    onStart?.call(h, 1, 1);
    appDb.db.execute(
      'INSERT INTO document '
      '(title, file_path, file_hash, page_count, indexed_pages, folder_id) '
      "VALUES (?, '/x/h.pdf', 'h', 10, 4, ?)",
      [h.title, library.builtIn(FolderKind.handbook).id],
    );
    onProgress?.call(4, 10);
    await finish.future;
    appDb.db.execute('UPDATE document SET indexed_pages = 10');
    seeded = true;
    return 1;
  }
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

  Widget app({HandbookSeeder? seeder, JsonModel? override}) => MaterialApp(
    home: AppShell(
      appDb: appDb,
      library: PdfLibrary(appDb, storageDir: Directory.systemTemp),
      engine: SearchEngine(appDb),
      store: store,
      seeder: seeder,
      modelFor: (provider, _, _) {
        usedProvider = provider;
        return override ?? model!;
      },
      verifyKey: (provider, key) async => key == 'good-key'
          ? const KeyCheck.ok()
          : const KeyCheck.fail('API 키가 올바르지 않습니다.'),
    ),
  );

  int addDoc(String title, List<String> pages, {int? indexed, int? folder}) {
    appDb.db.execute(
      'INSERT INTO document '
      '(title, file_path, file_hash, page_count, indexed_pages, folder_id) '
      'VALUES (?, ?, ?, ?, ?, ?)',
      [
        title,
        '/x/$title.pdf',
        title,
        pages.length,
        indexed ?? pages.length,
        folder,
      ],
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

  /// 대학요람 폴더의 id.
  int handbook() =>
      appDb.db
              .select("SELECT id FROM folder WHERE kind = 'handbook'")
              .single['id']
          as int;

  /// 강의명 폴더를 만든다.
  int addFolder(String name) {
    appDb.db.execute("INSERT INTO folder (name, kind) VALUES (?, 'course')", [
      name,
    ]);
    return appDb.db.lastInsertRowId;
  }

  String folderOf(String title) =>
      appDb.db.select(
            'SELECT f.name FROM document d JOIN folder f ON f.id = d.folder_id '
            'WHERE d.title = ?',
            [title],
          ).single['name']
          as String;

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
      // 모델 메뉴까지 한 화면에 보이도록 세로를 키운다.
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app());
      await ask(tester, '경사하강법?');

      expect(find.text('API 키가 필요합니다'), findsOneWidget);
      await tester.tap(find.text('설정 열기'));
      await tester.pumpAndSettle();
      // 설정 메뉴에서 AI 키 입력 화면으로 들어간다.
      await tester.tap(find.byKey(const Key('menuAi')));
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
      expect(find.text('현재 사용 중: OpenAI (GPT-6 Luna)'), findsOneWidget);
      expect(store.provider, AiProvider.openai);
      expect(store.apiKey, 'good-key');
      expect(store.keyFor(AiProvider.anthropic), isNull);

      // 키가 저장되면 모델 메뉴가 나오고, 기본은 GPT-6 Luna다.
      expect(find.text('사용할 모델'), findsOneWidget);
      expect(store.modelFor(AiProvider.openai).id, 'gpt-6-luna');
      await tester.tap(find.text('GPT-6.2 Sol'));
      await tester.pumpAndSettle();
      expect(store.modelFor(AiProvider.openai).id, 'gpt-6.2-sol');
      expect(find.text('현재 사용 중: OpenAI (GPT-6.2 Sol)'), findsOneWidget);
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
      // 의도 분석은 끝났으니 다시 시도하면 그다음 단계부터 이어서 한다.
      expect(find.text('이어서 다시 시도'), findsOneWidget);
      expect(store.maps(), isEmpty);
    });

    testWidgets('AI 검색도 고른 파일에서만 근거를 찾는다', (tester) async {
      addDoc('고른 강의', ['경사하강법에서 학습률은 보폭이다']);
      addDoc('다른 강의', ['학습률 학습률 학습률 다른 과목']);
      store.apiKey = 'k';
      final scripted = ScriptedModel([plan('process', 'flow'), flow('학습률')]);
      await tester.pumpWidget(app(override: scripted));
      expect(find.text('자료 2개에서 찾기'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('fileFilter')));
      await tester.tap(find.byKey(const Key('fileFilter')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, '고른 강의'));
      await tester.pump();
      await tester.tap(find.text('1개 파일에서 찾기'));
      await tester.pumpAndSettle();
      expect(find.text('자료 1개에서 찾기', skipOffstage: false), findsOneWidget);

      // 홈 화면 맨 위의 입력창으로 다시 올라간다.
      await tester.drag(
        find.byType(ListView).hitTestable().first,
        const Offset(0, 1000),
      );
      await tester.pumpAndSettle();
      await ask(tester, '학습률이 왜 중요해?');

      expect(find.text('학습률'), findsWidgets);
      // 의도 분석에는 고른 자료 목록만, 구조화에는 고른 자료의 근거만 넘긴다.
      expect(scripted.users[0], contains('고른 강의'));
      expect(scripted.users[0], isNot(contains('다른 강의')));
      expect(scripted.users[1], contains('보폭'));
      expect(scripted.users[1], isNot(contains('다른 과목')));
    });

    testWidgets('고른 범위에 색인된 자료가 없으면 질문을 보내지 않는다', (tester) async {
      addDoc('강의', ['학습률']);
      await tester.pumpWidget(app());
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '대학요람').first);
      await tester.tap(find.widgetWithText(ChoiceChip, '대학요람').first);
      await tester.pumpAndSettle();

      expect(find.text('고른 범위에 자료 없음'), findsOneWidget);
      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(find.byType(TextField), '학습률');
      await tester.pump();
      final send = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.arrow_upward),
      );
      expect(send.onPressed, isNull);
    });

    testWidgets('연결이 끊기면 이어서 다시 시도로 끊긴 단계부터 진행한다', (tester) async {
      addDoc('강의', ['생명주기 순서는 onCreate 다음 onStart, 학습률']);
      store.apiKey = 'k';
      final scripted = ScriptedModel([
        plan('process', 'flow'),
        ClaudeException('서버에 연결하지 못했습니다.', connection: true),
        flow('생명주기'),
      ]);
      model = null;
      await tester.pumpWidget(app(override: scripted));
      await ask(tester, '생명주기 순서');

      expect(find.text('답을 만들지 못했어요'), findsOneWidget);
      expect(find.textContaining("'지식 구조화' 단계부터"), findsOneWidget);
      await tester.ensureVisible(find.text('이어서 다시 시도'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('이어서 다시 시도'));
      await tester.pumpAndSettle();

      expect(find.text('생명주기'), findsOneWidget);
      expect(scripted.calls, 3); // 의도 분석을 다시 부르지 않았다
      expect(store.maps().single.structure.title, '생명주기');
    });

    testWidgets('백그라운드에서 연결이 끊기면 앱으로 돌아올 때 자동으로 이어서 한다', (tester) async {
      addDoc('강의', ['생명주기 순서는 onCreate 다음 onStart, 학습률']);
      store.apiKey = 'k';
      final gate = Completer<void>();
      final scripted = ScriptedModel(
        [
          plan('process', 'flow'),
          ClaudeException('서버에 연결하지 못했습니다.', connection: true),
          flow('생명주기'),
        ],
        gateAt: 1,
        gate: gate,
      );
      await tester.pumpWidget(app(override: scripted));
      await tester.enterText(find.byType(TextField), '생명주기 순서');
      await tester.pump();
      await tester.tap(find.byTooltip('질문하기'));
      await tester.pump();
      await tester.pump();

      // 구조화 호출 중에 앱을 내리면 연결이 끊긴다.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(scripted.calls, 2);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('생명주기'), findsOneWidget);
      expect(scripted.calls, 3);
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
      // 삭제 전 확인 대화상자가 뜬다. 취소하면 지도가 남는다.
      expect(find.text('지도 삭제'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(store.maps(), isNotEmpty);

      await tester.tap(find.byTooltip('삭제'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('삭제'),
        ),
      );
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

    Finder chip(String label) => find.widgetWithText(ChoiceChip, label);
    Finder tile(String label) => find.widgetWithText(ListTile, label);

    /// 파일 고르기 시트에서 고른 파일을 적용한다.
    Future<void> apply(WidgetTester tester) async {
      await tester.tap(find.textContaining('파일에서 찾기'));
      await tester.pumpAndSettle();
    }

    void narrow(WidgetTester tester) {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    /// 자료함에서 [새 폴더] 칩으로 폴더를 만든다.
    Future<void> createFolder(WidgetTester tester, String name) async {
      await tester.ensureVisible(find.widgetWithText(ActionChip, '새 폴더'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, '새 폴더'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('folderName')), name);
      await tester.tap(find.widgetWithText(FilledButton, '만들기'));
      await tester.pumpAndSettle();
    }

    testWidgets('자료함은 폴더별로 묶어 보여 주고 칩으로 한 폴더만 본다', (tester) async {
      addDoc('2026학년도 대학요람', ['가'], folder: handbook());
      addDoc('2025학년도 대학요람', ['가'], folder: handbook());
      addDoc('머신러닝 3주차', ['가']);
      addDoc('액티비티 생명주기', ['가'], folder: addFolder('모바일프로그래밍'));
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');

      expect(chip('전체 4'), findsOneWidget);
      expect(chip('대학요람 2'), findsOneWidget);
      expect(chip('강의 자료 1'), findsOneWidget);
      expect(chip('모바일프로그래밍 1'), findsOneWidget);
      expect(find.text('대학요람 2개'), findsOneWidget);
      expect(find.text('강의 자료 1개'), findsOneWidget);
      expect(find.text('모바일프로그래밍 1개'), findsOneWidget);

      await tester.tap(chip('대학요람 2'));
      await tester.pumpAndSettle();
      expect(find.text('2026학년도 대학요람'), findsOneWidget);
      expect(find.text('2025학년도 대학요람'), findsOneWidget);
      expect(find.text('머신러닝 3주차'), findsNothing);
      expect(find.text('액티비티 생명주기'), findsNothing);
      // 기본 폴더에는 폴더 메뉴가 없다.
      expect(find.byTooltip('폴더 메뉴'), findsNothing);

      await tester.tap(chip('모바일프로그래밍 1'));
      await tester.pumpAndSettle();
      expect(find.text('액티비티 생명주기'), findsOneWidget);
      expect(find.text('2026학년도 대학요람'), findsNothing);
      expect(find.byTooltip('폴더 메뉴'), findsOneWidget);
    });

    testWidgets('빈 폴더는 안내와 추가 버튼을 보여 준다', (tester) async {
      addDoc('머신러닝 3주차', ['가']);
      addFolder('자료구조');
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');

      await tester.tap(chip('대학요람 0'));
      await tester.pumpAndSettle();
      expect(find.textContaining("'대학요람' 폴더에 자료가 없습니다."), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'PDF 추가'), findsOneWidget);

      await tester.tap(chip('자료구조 0'));
      await tester.pumpAndSettle();
      expect(find.textContaining("'자료구조' 폴더에 자료가 없습니다."), findsOneWidget);
      expect(find.text('PDF 추가'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'PDF 추가'), findsOneWidget);
    });

    testWidgets('강의명으로 새 폴더를 만들면 칩이 생기고 그 폴더를 보여 준다', (tester) async {
      addDoc('머신러닝 3주차', ['가']);
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');

      await createFolder(tester, ' 모바일프로그래밍 ');

      expect(chip('모바일프로그래밍 0'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(chip('모바일프로그래밍 0')).selected, isTrue);
      expect(find.text('모바일프로그래밍 0개'), findsOneWidget);
      expect(find.textContaining("'모바일프로그래밍' 폴더에 자료가 없습니다."), findsOneWidget);
      expect(
        appDb.db
            .select("SELECT name FROM folder WHERE kind = 'course'")
            .single['name'],
        '모바일프로그래밍',
      );
    });

    testWidgets('빈 이름이나 이미 있는 이름으로는 폴더를 만들 수 없다', (tester) async {
      addFolder('모바일 프로그래밍');
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');

      await createFolder(tester, '');
      expect(find.text('폴더 이름을 입력해 주세요.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('folderName')), '모바일프로그래밍');
      await tester.pump();
      expect(find.text('폴더 이름을 입력해 주세요.'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, '만들기'));
      await tester.pumpAndSettle();
      expect(find.text('같은 이름의 폴더가 이미 있습니다.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('folderName')), '강의 자료');
      await tester.tap(find.widgetWithText(FilledButton, '만들기'));
      await tester.pumpAndSettle();
      expect(find.text('같은 이름의 폴더가 이미 있습니다.'), findsOneWidget);

      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(appDb.db.select('SELECT * FROM folder').length, 3);
    });

    testWidgets('문서 메뉴의 폴더 이동으로 만든 폴더에 옮긴다', (tester) async {
      addDoc('액티비티 생명주기', ['가']);
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');
      await createFolder(tester, '모바일프로그래밍');
      await tester.tap(chip('전체 1'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('더보기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('폴더 이동'));
      await tester.pumpAndSettle();

      // 모든 폴더가 나오고 지금 폴더는 고를 수 없다.
      expect(find.text('어느 폴더로 옮길까요?'), findsOneWidget);
      expect(tile('대학요람'), findsOneWidget);
      expect(tester.widget<ListTile>(tile('강의 자료')).enabled, isFalse);
      expect(tile('새 폴더 만들기'), findsOneWidget);
      await tester.tap(tile('모바일프로그래밍'));
      await tester.pumpAndSettle();

      expect(folderOf('액티비티 생명주기'), '모바일프로그래밍');
      expect(chip('모바일프로그래밍 1'), findsOneWidget);
      expect(chip('강의 자료 0'), findsOneWidget);
      expect(find.text('모바일프로그래밍 1개'), findsOneWidget);
    });

    testWidgets('폴더 이동에서 새 폴더를 만들어 바로 옮긴다', (tester) async {
      addDoc('트리와 그래프', ['가']);
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');

      await tester.tap(find.byTooltip('더보기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('폴더 이동'));
      await tester.pumpAndSettle();
      await tester.tap(tile('새 폴더 만들기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('folderName')), '자료구조');
      await tester.tap(find.widgetWithText(FilledButton, '만들기'));
      await tester.pumpAndSettle();

      expect(folderOf('트리와 그래프'), '자료구조');
      expect(chip('자료구조 1'), findsOneWidget);
    });

    testWidgets('만든 폴더의 이름을 바꾼다', (tester) async {
      addDoc('트리와 그래프', ['가'], folder: addFolder('자료구조'));
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');

      await tester.tap(find.byTooltip('폴더 메뉴'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('이름 바꾸기'));
      await tester.pumpAndSettle();
      expect(find.text('폴더 이름 바꾸기'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('folderName')))
            .controller!
            .text,
        '자료구조',
      );
      await tester.enterText(find.byKey(const Key('folderName')), '자료구조론');
      await tester.tap(find.widgetWithText(FilledButton, '바꾸기'));
      await tester.pumpAndSettle();

      expect(chip('자료구조론 1'), findsOneWidget);
      expect(find.text('자료구조론 1개'), findsOneWidget);
      expect(folderOf('트리와 그래프'), '자료구조론');
    });

    testWidgets('만든 폴더를 지우면 자료는 강의 자료로 옮겨진다', (tester) async {
      addDoc('트리와 그래프', ['가'], folder: addFolder('자료구조'));
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');
      await tester.tap(chip('자료구조 1'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('폴더 메뉴'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('폴더 삭제'));
      await tester.pumpAndSettle();
      expect(find.textContaining("자료 1개는 지우지 않고 '강의 자료' 폴더로"), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '폴더 삭제'));
      await tester.pumpAndSettle();

      // 보고 있던 폴더가 없어졌으니 전체로 돌아간다.
      expect(chip('자료구조 1'), findsNothing);
      expect(tester.widget<ChoiceChip>(chip('전체 1')).selected, isTrue);
      expect(chip('강의 자료 1'), findsOneWidget);
      expect(find.text('트리와 그래프'), findsOneWidget);
      expect(folderOf('트리와 그래프'), '강의 자료');
    });

    testWidgets('문서 메뉴에서 삭제한다', (tester) async {
      addDoc('학사안내', ['가']);
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');

      await tester.tap(find.byTooltip('더보기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '삭제'));
      await tester.pumpAndSettle();

      // 삭제는 휴지통으로 옮긴다. 자료함에서는 사라지고 DB 행은 남는다.
      expect(find.textContaining('등록된 문서가 없습니다.'), findsOneWidget);
      expect(
        appDb.db.select('SELECT * FROM document WHERE deleted_at IS NOT NULL'),
        hasLength(1),
      );
    });

    testWidgets('전체를 보다가 PDF를 추가하면 넣을 폴더를 묻는다', (tester) async {
      addDoc('학사안내', ['가']);
      addFolder('자료구조');
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');

      await tester.tap(find.text('PDF 추가'));
      await tester.pumpAndSettle();

      expect(find.text('어느 폴더에 추가할까요?'), findsOneWidget);
      expect(tile('대학요람'), findsOneWidget);
      expect(tile('강의 자료'), findsOneWidget);
      expect(tile('자료구조'), findsOneWidget);
      expect(tile('새 폴더 만들기'), findsOneWidget);
    });

    testWidgets('기본 대학요람을 넣는 동안 진행 상황을 보여 주고 추가를 막는다', (tester) async {
      final seeder = FakeSeeder(
        appDb,
        PdfLibrary(appDb, storageDir: Directory.systemTemp),
        store,
      );
      await tester.pumpWidget(app(seeder: seeder));
      await goTo(tester, '자료함');

      expect(
        find.textContaining("'2026학년도 대학요람' 색인 중 (4/10쪽)"),
        findsOneWidget,
      );
      expect(find.textContaining('(1/1권)'), findsOneWidget);
      expect(chip('대학요람 1'), findsOneWidget);
      expect(find.text('색인 미완료 4/10쪽'), findsOneWidget);
      expect(
        tester
            .widget<FloatingActionButton>(find.byType(FloatingActionButton))
            .onPressed,
        isNull,
      );

      seeder.finish.complete();
      await tester.pumpAndSettle();

      expect(find.byType(IndexProgress), findsNothing);
      expect(find.text('10쪽'), findsOneWidget);
      expect(
        tester
            .widget<FloatingActionButton>(find.byType(FloatingActionButton))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('검색 범위를 폴더 칩으로 좁힌다. 만든 폴더도 고를 수 있다', (tester) async {
      addDoc('2026학년도 대학요람', ['졸업 이수 학점은 130학점'], folder: handbook());
      addDoc('머신러닝 3주차', ['이 과목의 졸업 이수 학점 반영']);
      addDoc('액티비티 생명주기', ['졸업 이수 학점과 무관'], folder: addFolder('모바일프로그래밍'));
      await tester.pumpWidget(app());
      await search(tester, '졸업 이수 학점');

      expect(find.text('검색 결과 3건'), findsOneWidget);

      await tester.tap(chip('대학요람'));
      await tester.pumpAndSettle();
      expect(find.text('검색 결과 1건'), findsOneWidget);
      expect(find.text('2026학년도 대학요람'), findsOneWidget);
      expect(find.text('머신러닝 3주차'), findsNothing);

      await tester.tap(chip('강의 자료'));
      await tester.pumpAndSettle();
      expect(find.text('검색 결과 1건'), findsOneWidget);
      expect(find.text('머신러닝 3주차'), findsOneWidget);

      await tester.tap(chip('모바일프로그래밍'));
      await tester.pumpAndSettle();
      expect(find.text('검색 결과 1건'), findsOneWidget);
      expect(find.text('액티비티 생명주기'), findsOneWidget);
      expect(find.text('머신러닝 3주차'), findsNothing);

      // 그 폴더의 파일만 고를 수 있다.
      await tester.tap(find.byKey(const Key('fileFilter')));
      await tester.pumpAndSettle();
      expect(tile('액티비티 생명주기'), findsOneWidget);
      expect(tile('머신러닝 3주차'), findsNothing);
      await tester.tap(tile('액티비티 생명주기'));
      await tester.pumpAndSettle();
      await apply(tester);
      expect(find.text('검색 결과 1건'), findsOneWidget);

      await tester.tap(chip('전체'));
      await tester.pumpAndSettle();
      expect(find.text('검색 결과 1건'), findsOneWidget); // 고른 파일은 그대로
    });

    testWidgets('자료함에서 만든 폴더가 검색 칩에 생기고, 지우면 전체로 돌아간다', (tester) async {
      addDoc('액티비티 생명주기', ['졸업 이수 학점과 무관']);
      addDoc('머신러닝 3주차', ['이 과목의 졸업 이수 학점 반영']);
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');
      await createFolder(tester, '모바일프로그래밍');
      await tester.tap(chip('전체 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('더보기').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('폴더 이동'));
      await tester.pumpAndSettle();
      await tester.tap(tile('모바일프로그래밍'));
      await tester.pumpAndSettle();
      final moved = appDb.db
          .select(
            'SELECT d.title FROM document d JOIN folder f ON f.id = d.folder_id '
            "WHERE f.kind = 'course'",
          )
          .single['title'];

      await search(tester, '졸업 이수 학점');
      // 검색 탭의 칩에는 문서 수가 붙지 않는다.
      await tester.tap(chip('모바일프로그래밍').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('검색 결과 1건'), findsOneWidget);
      expect(find.text('$moved'), findsOneWidget);

      // 폴더를 지우면 검색 범위가 전체로 돌아간다.
      await goTo(tester, '자료함');
      await tester.tap(chip('모바일프로그래밍 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('폴더 메뉴'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('폴더 삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '폴더 삭제'));
      await tester.pumpAndSettle();
      await goTo(tester, '검색');

      expect(chip('모바일프로그래밍'), findsNothing);
      expect(find.text('검색 결과 2건'), findsOneWidget);
    });

    testWidgets('검색할 파일을 여러 개 골라 그 파일들에서만 찾는다', (tester) async {
      addDoc('2025학년도 대학요람', ['졸업 이수 학점은 130학점'], folder: handbook());
      addDoc('2026학년도 대학요람', ['졸업 이수 학점은 134학점'], folder: handbook());
      addDoc('머신러닝 3주차', ['이 과목의 졸업 이수 학점 반영']);
      await tester.pumpWidget(app());
      await search(tester, '졸업 이수 학점');
      final fileChip = find.byKey(const Key('fileFilter')).hitTestable();
      expect(find.text('검색 결과 3건'), findsOneWidget);

      await tester.tap(fileChip);
      await tester.pumpAndSettle();
      await tester.tap(tile('2025학년도 대학요람'));
      await tester.pump();
      await tester.tap(tile('머신러닝 3주차'));
      await tester.pump();
      expect(find.text('2개 파일에서 찾기'), findsOneWidget);
      await apply(tester);

      expect(
        find.descendant(of: fileChip, matching: find.text('파일 2개')),
        findsOneWidget,
      );
      expect(find.text('검색 결과 2건'), findsOneWidget);
      expect(find.textContaining('134학점', findRichText: true), findsNothing);

      // 고른 파일이 하나만 있는 폴더로 바꾸면 그 파일만 남는다.
      await tester.tap(chip('대학요람').hitTestable());
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: fileChip, matching: find.text('2025학년도 대학요람')),
        findsOneWidget,
      );
      expect(find.text('검색 결과 1건'), findsOneWidget);
    });

    testWidgets('검색할 파일을 고르면 그 파일에서만 찾는다', (tester) async {
      addDoc('2025학년도 대학요람', ['졸업 이수 학점은 130학점'], folder: handbook());
      addDoc('2026학년도 대학요람', ['졸업 이수 학점은 134학점'], folder: handbook());
      addDoc('머신러닝 3주차', ['이 과목의 졸업 이수 학점 반영']);
      await tester.pumpWidget(app());
      await search(tester, '졸업 이수 학점');
      final fileChip = find.byKey(const Key('fileFilter'));

      expect(
        find.descendant(of: fileChip, matching: find.text('모든 파일')),
        findsOneWidget,
      );

      // 고른 폴더의 파일만 목록에 나온다.
      await tester.tap(chip('대학요람'));
      await tester.pumpAndSettle();
      await tester.tap(fileChip);
      await tester.pumpAndSettle();
      expect(tile('모든 파일'), findsOneWidget);
      expect(tile('2025학년도 대학요람'), findsOneWidget);
      expect(tile('2026학년도 대학요람'), findsOneWidget);
      expect(tile('머신러닝 3주차'), findsNothing);

      await tester.tap(tile('2025학년도 대학요람'));
      await tester.pumpAndSettle();
      await apply(tester);
      expect(
        find.descendant(of: fileChip, matching: find.text('2025학년도 대학요람')),
        findsOneWidget,
      );
      expect(find.text('검색 결과 1건'), findsOneWidget);
      expect(find.textContaining('130학점', findRichText: true), findsOneWidget);
      expect(find.textContaining('134학점', findRichText: true), findsNothing);

      // 그 파일이 없는 폴더로 바꾸면 모든 파일로 돌아간다.
      await tester.tap(chip('강의 자료'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: fileChip, matching: find.text('모든 파일')),
        findsOneWidget,
      );
      expect(find.text('검색 결과 1건'), findsOneWidget);
      expect(find.text('머신러닝 3주차'), findsOneWidget);

      // 다시 고른 뒤 "모든 파일"로 되돌린다.
      await tester.tap(chip('전체'));
      await tester.pumpAndSettle();
      await tester.tap(fileChip);
      await tester.pumpAndSettle();
      await tester.tap(tile('2026학년도 대학요람'));
      await tester.pumpAndSettle();
      await apply(tester);
      expect(find.text('검색 결과 1건'), findsOneWidget);
      await tester.tap(fileChip);
      await tester.pumpAndSettle();
      await tester.tap(tile('모든 파일'));
      await tester.pumpAndSettle();
      expect(find.text('검색 결과 3건'), findsOneWidget);
    });

    testWidgets('고른 범위에 결과가 없으면 범위를 알려 준다', (tester) async {
      addDoc('머신러닝 3주차', ['졸업 이수 학점']);
      await tester.pumpWidget(app());
      await search(tester, '졸업 이수 학점');

      await tester.tap(chip('대학요람'));
      await tester.pumpAndSettle();

      expect(find.textContaining('고른 범위에'), findsOneWidget);
    });

    testWidgets('좁은 화면(320dp)에서 폴더가 많아도 자료함과 검색이 넘치지 않는다', (tester) async {
      narrow(tester);
      const long = '2026학년도 한국기술교육대학교 대학요람 전체 통합본 최종 수정판';
      const longFolder = '아주 긴 강의 이름을 가진 폴더 캡스톤디자인 종합설계 2';
      addDoc(long, ['졸업 이수 학점은 130학점'], folder: handbook());
      addDoc('머신러닝 3주차', ['졸업 이수 학점'], indexed: 0);
      for (var i = 1; i <= 12; i++) {
        addFolder('전공과목 $i');
      }
      addDoc('긴 폴더의 자료', ['졸업 이수 학점 안내'], folder: addFolder(longFolder));
      await tester.pumpWidget(app());

      await goTo(tester, '자료함');
      expect(tester.takeException(), isNull);

      // 칩 줄 끝의 폴더와 [새 폴더]까지 밀어서 누를 수 있다.
      await tester.ensureVisible(chip('$longFolder 1'));
      await tester.pumpAndSettle();
      await tester.tap(chip('$longFolder 1'));
      await tester.pumpAndSettle();
      expect(find.text('긴 폴더의 자료'), findsOneWidget);
      expect(find.byTooltip('폴더 메뉴'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.widgetWithText(ActionChip, '새 폴더'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(ActionChip, '새 폴더').hitTestable(),
        findsOneWidget,
      );

      // 폴더 고르기 시트도 넘치지 않는다.
      await tester.tap(find.byTooltip('더보기').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('폴더 이동'));
      await tester.pumpAndSettle();
      expect(find.text('어느 폴더로 옮길까요?'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await search(tester, '졸업 이수 학점');
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(chip(longFolder));
      await tester.pumpAndSettle();
      await tester.tap(chip(longFolder));
      await tester.pumpAndSettle();
      expect(find.text('검색 결과 1건'), findsOneWidget);
      await tester.ensureVisible(chip('대학요람'));
      await tester.pumpAndSettle();
      await tester.tap(chip('대학요람'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fileFilter')));
      await tester.pumpAndSettle();
      await tester.tap(tile(long));
      await tester.pumpAndSettle();
      await apply(tester);
      expect(find.text('검색 결과 1건'), findsOneWidget);
      expect(tester.takeException(), isNull);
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

  group('설정과 휴지통', () {
    Future<void> openSettings(WidgetTester tester) async {
      await goTo(tester, '홈');
      await tester.tap(find.byTooltip('설정'));
      await tester.pumpAndSettle();
    }

    Future<void> openTrash(WidgetTester tester) async {
      await openSettings(tester);
      await tester.tap(find.byKey(const Key('menuTrash')));
      await tester.pumpAndSettle();
    }

    testWidgets('설정은 메뉴 버튼으로 나뉘고 각 항목이 설정 화면을 연다', (tester) async {
      await tester.pumpWidget(app());
      await openSettings(tester);

      expect(find.byKey(const Key('menuAi')), findsOneWidget);
      expect(find.byKey(const Key('menuCourses')), findsOneWidget);
      expect(find.byKey(const Key('menuTrash')), findsOneWidget);

      await tester.tap(find.byKey(const Key('menuCourses')));
      await tester.pumpAndSettle();
      expect(find.text('내 이수 내역'), findsOneWidget);
    });

    testWidgets('삭제한 문서는 휴지통에 있고 자료함과 검색에서 빠진다', (tester) async {
      addDoc('학사안내', ['학습률이 크면 발산']);
      await tester.pumpWidget(app());
      await goTo(tester, '자료함');
      await tester.tap(find.byTooltip('더보기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '삭제'));
      await tester.pumpAndSettle();

      // 설정과 휴지통 화면을 닫고 검색 탭으로 간다.
      while (tester.any(find.byType(BackButton)) ||
          tester.any(find.byType(CloseButton))) {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      await goTo(tester, '검색');
      await tester.enterText(find.byType(TextField), '학습률');
      await tester.pump(const Duration(milliseconds: 300));
      // 자료가 모두 휴지통에 있으니 검색 대상이 없다고 안내한다.
      expect(find.textContaining('먼저 PDF를 등록해 주세요'), findsOneWidget);

      await openTrash(tester);
      expect(find.text('학사안내'), findsOneWidget);
    });

    testWidgets('휴지통에서 복원하면 다시 자료함에 나온다', (tester) async {
      final id = addDoc('학사안내', ['가']);
      appDb.db.execute('UPDATE document SET deleted_at = ? WHERE id = ?', [
        DateTime.now().millisecondsSinceEpoch,
        id,
      ]);
      await tester.pumpWidget(app());
      await openTrash(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('복원'));
      await tester.pumpAndSettle();
      expect(find.text('학사안내'), findsNothing);
      expect(
        appDb.db.select('SELECT deleted_at FROM document WHERE id = ?', [
          id,
        ]).first['deleted_at'],
        isNull,
      );
    });

    testWidgets('휴지통에서 선택한 문서를 일괄 영구 삭제한다', (tester) async {
      for (final t in ['가', '나', '다']) {
        final id = addDoc(t, ['본문$t']);
        appDb.db.execute('UPDATE document SET deleted_at = ? WHERE id = ?', [
          DateTime.now().millisecondsSinceEpoch,
          id,
        ]);
      }
      await tester.pumpWidget(app());
      await openTrash(tester);

      await tester.longPress(find.text('가'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('나'));
      await tester.pumpAndSettle();
      expect(find.text('2개 선택'), findsOneWidget);

      await tester.tap(find.byTooltip('선택 영구 삭제'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '영구 삭제'));
      await tester.pumpAndSettle();

      expect(appDb.db.select('SELECT title FROM document'), [
        {'title': '다'},
      ]);
    });

    testWidgets('휴지통 비우기는 모든 문서를 영구 삭제한다', (tester) async {
      final id = addDoc('가', ['본문']);
      appDb.db.execute('UPDATE document SET deleted_at = ? WHERE id = ?', [
        DateTime.now().millisecondsSinceEpoch,
        id,
      ]);
      await tester.pumpWidget(app());
      await openTrash(tester);

      await tester.tap(find.text('휴지통 비우기'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '모두 비우기'));
      await tester.pumpAndSettle();

      expect(appDb.db.select('SELECT * FROM document'), isEmpty);
      expect(find.textContaining('휴지통이 비어 있습니다.'), findsOneWidget);
    });
  });
}
