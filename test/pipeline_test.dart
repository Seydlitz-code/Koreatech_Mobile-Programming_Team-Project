import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pdf_search_app/ai/claude_client.dart';
import 'package:pdf_search_app/ai/openai_client.dart';
import 'package:pdf_search_app/ai/provider.dart';
import 'package:pdf_search_app/ai/pipeline.dart';
import 'package:pdf_search_app/ai/structure.dart';
import 'package:pdf_search_app/db.dart';
import 'package:pdf_search_app/library.dart';
import 'package:pdf_search_app/search.dart';
import 'package:pdf_search_app/store.dart';

/// 정해 둔 JSON을 순서대로 돌려주고, 받은 요청을 기록한다.
class FakeModel implements JsonModel {
  FakeModel(this.replies);
  final List<Map<String, Object?>> replies;
  final calls = <({String system, String user, String effort, bool fast})>[];

  @override
  Future<Map<String, Object?>> complete({
    required String system,
    required String user,
    required Map<String, Object?> schema,
    required String effort,
    bool fast = false,
  }) async {
    calls.add((system: system, user: user, effort: effort, fast: fast));
    return replies[calls.length - 1];
  }
}

Map<String, Object?> roadmapJson() => {
  'structure': 'roadmap',
  'title': '모바일 프로그래밍까지',
  'summary': '',
  'advice': '자바 프로그래밍을 먼저 들으세요.',
  'metrics': <Object?>[],
  'nodes': [
    {
      'id': 'java',
      'label': '자바 프로그래밍',
      'role': 'course',
      'parent_id': null,
      'group': '2학년 1학기',
      'order': 0,
      'status': 'todo',
      'detail': '',
      'source_doc_id': 1,
      'source_page': 2,
      'quote': null,
    },
  ],
};

final ok = jsonEncode({
  'stop_reason': 'end_turn',
  'content': [
    {'type': 'text', 'text': '{"ok": 1}'},
  ],
});

Map<String, Object?> node(String id, {int? doc, int? page, String? quote}) => {
  'id': id,
  'label': id,
  'role': 'child',
  'parent_id': null,
  'group': null,
  'order': 0,
  'status': 'none',
  'detail': '',
  'source_doc_id': doc,
  'source_page': page,
  'quote': quote,
};

void main() {
  late AppDb appDb;
  late AppStore store;
  late SearchEngine engine;

  setUp(() {
    appDb = AppDb.inMemory();
    store = AppStore(appDb);
    engine = SearchEngine(appDb);
  });
  tearDown(() => appDb.db.dispose());

  PdfDoc addDoc(String title, List<String> pages) {
    appDb.db.execute(
      'INSERT INTO document (title, file_path, file_hash, page_count, indexed_pages) '
      'VALUES (?, ?, ?, ?, ?)',
      [title, '/x/$title.pdf', title, pages.length, pages.length],
    );
    final id = appDb.db.lastInsertRowId;
    for (var i = 0; i < pages.length; i++) {
      appDb.db.execute(
        'INSERT INTO chunk (doc_id, page_no, text, compact) VALUES (?, ?, ?, ?)',
        [id, i + 1, pages[i], AppDb.compact(pages[i])],
      );
    }
    return PdfLibrary(
      appDb,
      storageDir: Directory.systemTemp,
    ).documents().firstWhere((d) => d.id == id);
  }

  group('AppStore', () {
    test('API 키를 저장하고 빈 값이면 지운다', () {
      expect(store.apiKey, isNull);
      store.apiKey = '  key-1 ';
      expect(store.apiKey, 'key-1');
      store.apiKey = '';
      expect(store.apiKey, isNull);
    });

    test('자기 점검은 띄어쓰기가 달라도 같은 개념으로 본다', () {
      store.setUnderstanding('학습 률', Understanding.unknown);
      expect(store.understanding('학습률'), Understanding.unknown);
      store.setUnderstanding('학습률', Understanding.known);
      expect(store.checks().single.state, Understanding.known);
      store.setUnderstanding('학습률', null);
      expect(store.checks(), isEmpty);
    });

    test('지도를 저장하고 최근 것부터 돌려준다', () {
      final s = KnowledgeStructure.fromJson(roadmapJson());
      store.saveMap('첫 질문', s);
      final id = store.saveMap('둘째 질문', s);
      expect(store.maps().map((m) => m.question), ['둘째 질문', '첫 질문']);
      expect(store.maps(limit: 1).single.structure.title, '모바일 프로그래밍까지');
      store.deleteMap(id);
      expect(store.maps().single.question, '첫 질문');
    });

    test('이수 내역은 성적을 대문자로 저장하고 빈 과목명은 무시한다', () {
      store.addCourse('이산수학', grade: 'f', term: '2학년 1학기');
      store.addCourse('  ');
      final c = store.courses().single;
      expect((c.name, c.grade), ('이산수학', 'F'));
      store.removeCourse(c.id);
      expect(store.courses(), isEmpty);
    });
  });

  group('AppStore 결과 재사용과 이수 학점', () {
    KnowledgeStructure st(String title) => KnowledgeStructure.fromJson({
      'structure': 'flow',
      'title': title,
      'summary': '',
      'advice': null,
      'metrics': <Object?>[],
      'nodes': [node('a')],
    });

    test('같은 질문은 하나만 남기고, 같은 자료일 때만 다시 쓴다', () {
      store.saveMap('경사하강법?', st('첫 결과'), docsKey: '1:3');
      store.saveMap('경사 하강법?', st('새 결과'), docsKey: '1:3');

      expect(store.maps().map((m) => m.structure.title), ['새 결과']);
      expect(store.findMap('경사하강법 ?', '1:3')!.structure.title, '새 결과');
      expect(store.findMap('경사하강법?', '1:3,2:5'), isNull); // 자료가 늘었다
      expect(store.findMap('다른 질문', '1:3'), isNull);
    });

    test('자료 표시는 순서와 무관하다', () {
      expect(
        AppStore.docsKeyOf([(id: 2, pages: 5), (id: 1, pages: 3)]),
        AppStore.docsKeyOf([(id: 1, pages: 3), (id: 2, pages: 5)]),
      );
    });

    test('이수 내역에 학점과 이수구분을 저장한다', () {
      store.addCourse('자료구조', grade: 'b+', credits: 3, category: '전공필수');
      final c = store.courses().single;
      expect((c.credits, c.category, c.passed), (3.0, '전공필수', true));
    });

    test('영역별 이수 학점은 성적이 있는 과목만 코드로 더한다', () {
      store
        ..addCourse('자료구조', grade: 'A0', credits: 3, category: '전공필수')
        ..addCourse('모바일', grade: 'B+', credits: 3, category: '전공선택')
        ..addCourse('이산수학', grade: 'F', credits: 3, category: '전공필수')
        ..addCourse('캡스톤', credits: 3, category: '전공필수') // 수강 중
        ..addCourse('글쓰기', grade: 'P', credits: 2, category: '교양필수');

      final m = courseMetrics(const [
        Metric(label: '전공', current: 99, required: 72),
        Metric(label: '전공필수', current: 99, required: 30),
        Metric(label: '교양', current: 99, required: 30),
        Metric(label: '졸업 총학점', current: 99, required: 130),
      ], store.courses());

      expect(m.map((x) => x.current), [6.0, 3.0, 2.0, 8.0]);
      expect(m.map((x) => x.required), [72.0, 30.0, 30.0, 130.0]);
      expect(m.every((x) => x.computed), isTrue);
    });
  });

  group('학습 루프 기본', () {
    final t0 = DateTime(2026, 12, 7, 9);

    test('표시할 때 근거 문서를 저장하고, 모르는 개념은 바로 복습 대상이다', () {
      store
        ..setUnderstanding(
          '학습률',
          Understanding.unknown,
          docId: 3,
          page: 42,
          now: t0,
        )
        ..setUnderstanding('기울기', Understanding.known, now: t0);
      final c = {for (final e in store.checks()) e.label: e};

      expect((c['학습률']!.docId, c['학습률']!.page, c['학습률']!.box), (3, 42, 0));
      expect(c['기울기']!.box, 3);
      expect(c['기울기']!.dueAt, t0.add(const Duration(days: 7)));
      expect(store.dueChecks(t0).map((e) => e.label), ['학습률']);
      expect(
        store.dueChecks(t0.add(const Duration(days: 7))).map((e) => e.label),
        ['학습률', '기울기'],
      );

      // 근거 없이 다시 표시해도 이전 근거는 남는다.
      store.setUnderstanding('학습률', Understanding.unknown, now: t0);
      expect(store.checks().firstWhere((e) => e.label == '학습률').docId, 3);
    });

    test('퀴즈: 두 번 연속 맞히면 알아요, 틀리면 상자 0과 다음 날 복습', () {
      store.setUnderstanding('모멘텀', Understanding.unknown, now: t0);

      final first = store.recordQuizResult('모멘텀', true, now: t0);
      expect(
        (first.after, first.dueAt),
        (Understanding.unknown, t0.add(const Duration(days: 1))),
      );
      final second = store.recordQuizResult('모멘텀', true, now: t0);
      expect(
        (second.before, second.after),
        (Understanding.unknown, Understanding.known),
      );
      expect(second.dueAt, t0.add(const Duration(days: 3)));

      final wrong = store.recordQuizResult('모멘텀', false, now: t0);
      expect(
        (wrong.after, wrong.dueAt),
        (Understanding.unknown, t0.add(const Duration(days: 1))),
      );
      final e = store.checks().single;
      expect((e.box, e.source), (0, 'quiz'));
    });

    test('이전 버전 점검 행은 저장된 지도에서 근거 문서를 채운다', () {
      store.saveMap(
        '질문',
        KnowledgeStructure.fromJson({
          'structure': 'concept_map',
          'title': 't',
          'summary': '',
          'advice': null,
          'metrics': <Object?>[],
          'nodes': [node('학습 률', doc: 5, page: 9)],
        }),
      );
      appDb.db.execute(
        "INSERT INTO concept_check (key, label, state, updated_at) "
        "VALUES ('학습률', '학습률', 'unknown', 1)",
      );

      final reopened = AppStore(appDb);
      final e = reopened.checks().single;
      expect((e.docId, e.page), (5, 9));
    });

    test('질문이나 근거에 나오는 점검 개념만 다음 답변에 넣는다', () {
      store
        ..setUnderstanding('학습률', Understanding.unknown)
        ..setUnderstanding('onPause', Understanding.unknown)
        ..setUnderstanding('기울기', Understanding.known);
      final ctx = LearnerContext.of(store.checks(), [
        '경사하강법이 이해가 안 돼',
        '학습 률이 크면 발산. 기울기 반대 방향',
      ]);
      expect(ctx.unknown, ['학습률']);
      expect(ctx.known, ['기울기']);

      final user = Prompts.structureUser(
        '경사하강법?',
        SearchPlan.fromJson({
          'intent': 'concept',
          'structure': 'concept_map',
          'title': 't',
          'queries': ['경사하강법'],
          'use_course_records': false,
        }),
        const [],
        const [],
        learner: ctx,
      );
      expect(user, contains('학생이 모른다고 표시한 개념: 학습률'));
      expect(user, contains('비유 하나'));
      expect(user, contains('학생이 안다고 표시한 개념: 기울기'));
      expect(user, isNot(contains('onPause')));
    });
  });

  group('AI 제공자', () {
    test('제공자별 키를 따로 저장하고 apiKey는 선택한 쪽을 쓴다', () {
      expect(store.provider, AiProvider.anthropic);
      store.apiKey = 'ant';
      store.provider = AiProvider.openai;
      expect(store.apiKey, isNull);
      store.apiKey = 'oai';
      expect(store.keyFor(AiProvider.anthropic), 'ant');
      expect(store.keyFor(AiProvider.openai), 'oai');
    });

    test('키 검사: 200이면 통과, 401이면 실패, 각 회사 주소로 묻는다', () async {
      late http.Request sent;
      final okRes = await verifyKey(
        AiProvider.anthropic,
        ' sk-ant-good ',
        httpClient: MockClient((req) async {
          sent = req;
          return http.Response('{"data": []}', 200);
        }),
      );
      expect(okRes.ok, isTrue);
      expect(sent.url.host, 'api.anthropic.com');
      expect(sent.headers['x-api-key'], 'sk-ant-good');

      final bad = await verifyKey(
        AiProvider.openai,
        'sk-proj-bad',
        httpClient: MockClient((req) async {
          sent = req;
          return http.Response('{}', 401);
        }),
      );
      expect(bad.ok, isFalse);
      expect(sent.url.host, 'api.openai.com');
      expect(sent.headers['authorization'], 'Bearer sk-proj-bad');
    });

    test('제공자를 잘못 고른 키는 요청 없이 알려 준다', () async {
      var called = false;
      final client = MockClient((_) async {
        called = true;
        return http.Response('{}', 200);
      });
      final a = await verifyKey(
        AiProvider.anthropic,
        'sk-proj-abc',
        httpClient: client,
      );
      final b = await verifyKey(
        AiProvider.openai,
        'sk-ant-abc',
        httpClient: client,
      );
      final c = await verifyKey(AiProvider.openai, '  ', httpClient: client);
      expect([a.ok, b.ok, c.ok], [false, false, false]);
      expect(a.message, contains('OpenAI를 선택'));
      expect(called, isFalse);
    });
  });

  group('OpenAiClient', () {
    test('strict json_schema와 reasoning_effort를 보내고 JSON 본문을 꺼낸다', () async {
      late http.Request sent;
      final client = OpenAiClient(
        apiKey: 'sk-x',
        httpClient: MockClient((req) async {
          sent = req;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'choices': [
                  {
                    'finish_reason': 'stop',
                    'message': {'content': '{"ok": "한글"}', 'refusal': null},
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );
      final out = await client.complete(
        system: 's',
        user: 'u',
        schema: const {'type': 'object'},
        effort: 'low',
        fast: true,
      );

      expect(out, {'ok': '한글'});
      expect(sent.url.path, '/v1/chat/completions');
      expect(sent.headers['authorization'], 'Bearer sk-x');
      final body = jsonDecode(sent.body) as Map;
      expect(body['model'], 'gpt-5-mini');
      expect(body['reasoning_effort'], 'low');
      expect(body['messages'], [
        {'role': 'system', 'content': 's'},
        {'role': 'user', 'content': 'u'},
      ]);
      expect(body['response_format'], {
        'type': 'json_schema',
        'json_schema': {
          'name': 'result',
          'strict': true,
          'schema': {'type': 'object'},
        },
      });
    });

    test('거절, 길이 초과, 크레딧 부족을 사용자용 메시지로 바꾼다', () async {
      Map<String, Object?> choice(Map<String, Object?> c) => {
        'choices': [c],
      };
      expect(
        () => OpenAiClient.parseCompletion(
          choice({
            'finish_reason': 'stop',
            'message': {'content': null, 'refusal': '안 돼요'},
          }),
        ),
        throwsA(isA<ClaudeException>()),
      );
      expect(
        () => OpenAiClient.parseCompletion(
          choice({
            'finish_reason': 'length',
            'message': {'content': '{"a"', 'refusal': null},
          }),
        ),
        throwsA(
          isA<ClaudeException>().having((e) => e.message, 'm', contains('끊겼')),
        ),
      );
      final quota = OpenAiClient(
        apiKey: 'k',
        retryDelay: Duration.zero,
        httpClient: MockClient(
          (_) async => http.Response(
            '{"error": {"code": "insufficient_quota", "message": "x"}}',
            429,
          ),
        ),
      );
      await expectLater(
        quota.complete(system: '', user: '', schema: const {}, effort: 'low'),
        throwsA(
          isA<ClaudeException>().having((e) => e.message, 'm', contains('크레딧')),
        ),
      );
    });
  });

  group('ClaudeClient', () {
    test('스키마·effort·fallback을 담아 보내고 JSON 본문을 꺼낸다', () async {
      late http.Request sent;
      final client = ClaudeClient(
        apiKey: 'k',
        httpClient: MockClient((req) async {
          sent = req;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'stop_reason': 'end_turn',
                'content': [
                  {'type': 'thinking', 'thinking': ''},
                  {'type': 'text', 'text': '{"ok": "한글"}'},
                ],
              }),
            ),
            200,
          );
        }),
      );

      final out = await client.complete(
        system: 's',
        user: 'u',
        schema: const {'type': 'object'},
        effort: 'low',
      );

      expect(out, {'ok': '한글'});
      expect(sent.headers['x-api-key'], 'k');
      expect(sent.headers['anthropic-version'], '2026-10-21');
      final body = jsonDecode(sent.body) as Map;
      expect(body['model'], 'claude-opus-5-5');
      expect(body['output_config'], {
        'effort': 'low',
        'format': {
          'type': 'json_schema',
          'schema': {'type': 'object'},
        },
      });
      expect(body.containsKey('thinking'), isFalse);
    });

    test('fast 호출은 작은 모델을 쓰고 fallback을 보내지 않는다', () async {
      late http.Request sent;
      final client = ClaudeClient(
        apiKey: 'k',
        httpClient: MockClient((req) async {
          sent = req;
          return http.Response(ok, 200);
        }),
      );
      await client.complete(
        system: 's',
        user: 'u',
        schema: const {},
        effort: 'low',
        fast: true,
      );
      final body = jsonDecode(sent.body) as Map;
      expect(body['model'], 'claude-haiku-5-5');
      expect(body.containsKey('fallbacks'), isFalse);
      expect(sent.headers.containsKey('anthropic-beta'), isFalse);
    });

    test('Haiku를 고른 구조화 호출에는 fallback을 보내지 않는다', () async {
      late http.Request sent;
      final client = ClaudeClient(
        apiKey: 'k',
        model: 'claude-haiku-5-5',
        httpClient: MockClient((req) async {
          sent = req;
          return http.Response(ok, 200);
        }),
      );
      await client.complete(
        system: 's',
        user: 'u',
        schema: const {},
        effort: 'low',
      );
      final body = jsonDecode(sent.body) as Map;
      expect(body['model'], 'claude-haiku-5-5');
      expect(body.containsKey('fallbacks'), isFalse);
      expect(sent.headers.containsKey('anthropic-beta'), isFalse);
    });

    test('일시 오류(529)는 한 번 다시 시도한다', () async {
      var n = 0;
      final client = ClaudeClient(
        apiKey: 'k',
        retryDelay: Duration.zero,
        httpClient: MockClient((_) async {
          n++;
          return n == 1 ? http.Response('{}', 529) : http.Response(ok, 200);
        }),
      );
      final out = await client.complete(
        system: '',
        user: '',
        schema: const {},
        effort: 'low',
      );
      expect(out, {'ok': 1});
      expect(n, 2);
    });

    test('서버에 닿지 못한 실패는 연결 오류로 표시한다', () async {
      final down = ClaudeClient(
        apiKey: 'k',
        retryDelay: Duration.zero,
        httpClient: MockClient((_) async => throw http.ClientException('끊김')),
      );
      await expectLater(
        down.complete(system: '', user: '', schema: const {}, effort: 'low'),
        throwsA(
          isA<ClaudeException>().having(
            (e) => e.connection,
            'connection',
            true,
          ),
        ),
      );
    });

    test('두 번 연속 실패하면 오류를 알린다. 401은 다시 시도하지 않는다', () async {
      var n = 0;
      final busy = ClaudeClient(
        apiKey: 'k',
        retryDelay: Duration.zero,
        httpClient: MockClient((_) async {
          n++;
          return http.Response('{}', 503);
        }),
      );
      await expectLater(
        busy.complete(system: '', user: '', schema: const {}, effort: 'low'),
        throwsA(isA<ClaudeException>()),
      );
      expect(n, 2);

      n = 0;
      final bad = ClaudeClient(
        apiKey: 'k',
        retryDelay: Duration.zero,
        httpClient: MockClient((_) async {
          n++;
          return http.Response('{}', 401);
        }),
      );
      await expectLater(
        bad.complete(system: '', user: '', schema: const {}, effort: 'low'),
        throwsA(isA<ClaudeException>()),
      );
      expect(n, 1);
    });

    test('HTTP 오류는 사용자용 메시지로 바꾼다', () async {
      final client = ClaudeClient(
        apiKey: 'bad',
        httpClient: MockClient((_) async => http.Response('{}', 401)),
      );
      expect(
        client.complete(system: '', user: '', schema: const {}, effort: 'low'),
        throwsA(
          isA<ClaudeException>().having(
            (e) => e.message,
            'message',
            contains('API 키'),
          ),
        ),
      );
    });

    test('refusal과 max_tokens는 예외로 바꾼다', () {
      expect(
        () => ClaudeClient.parseMessage({'stop_reason': 'refusal'}),
        throwsA(isA<ClaudeException>()),
      );
      expect(
        () => ClaudeClient.parseMessage({
          'stop_reason': 'max_tokens',
          'content': <Object?>[],
        }),
        throwsA(isA<ClaudeException>()),
      );
    });
  });

  group('StructuredSearch', () {
    test('구조화 단계에서 연결이 끊기면 같은 체크포인트로 그 단계부터 이어서 한다', () async {
      final doc = addDoc('대학요람 2021', ['모바일프로그래밍 선수과목: 자바 프로그래밍']);
      final plan = {
        'intent': 'prerequisite',
        'structure': 'roadmap',
        'title': '모바일 프로그래밍까지',
        'queries': ['선수과목'],
        'use_course_records': false,
      };
      var calls = 0;
      final model = _ScriptedModel([
        plan,
        ClaudeException('서버에 연결하지 못했습니다.', connection: true),
        roadmapJson(),
      ], onCall: () => calls++);
      final search = StructuredSearch(
        model: model,
        appDb: appDb,
        engine: engine,
        store: store,
      );
      final cp = RunCheckpoint();

      await expectLater(
        search.run('선수과목?', [doc], checkpoint: cp),
        throwsA(isA<ClaudeException>()),
      );
      expect(calls, 2);
      expect(cp.next, Stage.structure);
      expect(cp.plan!.queries, ['선수과목']);
      expect(cp.candidates, isNotEmpty);

      final stages = <Stage>[];
      final result = await search.run(
        '선수과목?',
        [doc],
        checkpoint: cp,
        onProgress: (p) => stages.add(p.stage),
      );
      expect(result.kind, StructureKind.roadmap);
      expect(calls, 3); // 의도 분석을 다시 부르지 않았다
      expect(stages, [Stage.structure, Stage.structure, Stage.render]);
    });

    test('의도 분석에서 실패하면 다음에도 의도 분석부터 한다', () async {
      final doc = addDoc('강의', ['선수과목']);
      final model = _ScriptedModel([ClaudeException('끊김', connection: true)]);
      final cp = RunCheckpoint();
      await expectLater(
        StructuredSearch(
          model: model,
          appDb: appDb,
          engine: engine,
          store: store,
        ).run('질문', [doc], checkpoint: cp),
        throwsA(isA<ClaudeException>()),
      );
      expect(cp.isEmpty, isTrue);
      expect(cp.next, Stage.intent);
    });

    test('자료에 없는 학과를 물으면 구조화하지 않고 멈춘다', () async {
      final doc = addDoc('대학요람 2021', ['전기공학전공 졸업요건 총 130학점']);
      final model = FakeModel([
        {
          'intent': 'plan',
          'structure': 'plan',
          'title': '우주공학과 졸업요건',
          'queries': ['졸업요건'],
          'use_course_records': false,
          'subject': '우주공학과',
        },
        roadmapJson(),
      ]);

      await expectLater(
        StructuredSearch(
          model: model,
          appDb: appDb,
          engine: engine,
          store: store,
        ).run('우주공학과 졸업 요건 알려줘', [doc]),
        throwsA(
          isA<PipelineException>().having(
            (e) => e.message,
            'message',
            contains('우주공학과'),
          ),
        ),
      );
      expect(model.calls.length, 1); // 의도 분석만 하고 멈췄다
    });

    test('학과 이름의 꼬리(학과·전공)를 떼고 자료에서 찾는다', () async {
      final doc = addDoc('대학요람 2021', ['전기공학전공 졸업요건 총 130학점']);
      final model = FakeModel([
        {
          'intent': 'plan',
          'structure': 'plan',
          'title': '전기공학과 졸업요건',
          'queries': ['졸업요건'],
          'use_course_records': false,
          'subject': '전기공학과',
        },
        roadmapJson(),
      ]);

      final result = await StructuredSearch(
        model: model,
        appDb: appDb,
        engine: engine,
        store: store,
      ).run('전기공학과 졸업 요건?', [doc]);

      expect(result.kind, StructureKind.roadmap);
      expect(model.calls.length, 2);
    });

    test('의도 분석 → 검색 → 구조화 순서로 진행하고 근거 조각을 넘긴다', () async {
      final doc = addDoc('대학요람 2021', ['관계없는 쪽', '모바일프로그래밍 선수과목: 자바 프로그래밍']);
      store.addCourse('객체지향 프로그래밍', grade: 'A0');
      final model = FakeModel([
        {
          'intent': 'prerequisite',
          'structure': 'roadmap',
          'title': '모바일 프로그래밍까지',
          'queries': ['선수과목', '없는단어 모바일프로그래밍'],
          'use_course_records': true,
        },
        roadmapJson(),
      ]);
      final stages = <Stage>[];

      final result = await StructuredSearch(
        model: model,
        appDb: appDb,
        engine: engine,
        store: store,
      ).run('모바일 프로그래밍 선수과목?', [doc], onProgress: (p) => stages.add(p.stage));

      expect(stages, [
        Stage.intent,
        Stage.retrieve,
        Stage.rerank,
        Stage.structure,
        Stage.render,
      ]);
      expect(result.kind, StructureKind.roadmap);
      expect(model.calls.map((c) => c.effort), ['low', 'medium']);
      expect(model.calls.map((c) => c.fast), [true, false]); // 분류만 작은 모델
      final user = model.calls[1].user;
      expect(user, contains('[문서 ${doc.id} · 대학요람 2021 · 2쪽]'));
      expect(user, isNot(contains('관계없는 쪽')));
      expect(user, contains('객체지향 프로그래밍 (A0)'));
    });

    test('인용문을 원문에서 확인하고, 다른 쪽에 있으면 출처를 고친다', () {
      final doc = addDoc('강의', [
        '경사하강법에서 학습률이 너무 크면 발산한다',
        '모멘텀은 이전 기울기를 누적한다',
      ]);
      final s = StructuredSearch(
        model: FakeModel(const []),
        appDb: appDb,
        engine: engine,
        store: store,
      );
      final excerpts = s.retrieve(['학습률', '모멘텀'], [doc]);
      final r = s.verifyQuotes(
        KnowledgeStructure.fromJson({
          'structure': 'concept_map',
          'title': 't',
          'summary': '',
          'advice': null,
          'metrics': <Object?>[],
          'nodes': [
            node('ok', doc: doc.id, page: 1, quote: '학습률이 너무  크면'),
            node('moved', doc: doc.id, page: 1, quote: '이전 기울기를 누적'),
            node('fake', doc: doc.id, page: 1, quote: '학습률은 항상 0.01이다'),
            node('none'),
          ],
        }),
        excerpts,
      );

      final byId = {for (final n in r.nodes) n.id: n};
      expect(byId['ok']!.quoteVerified, isTrue);
      expect(
        (byId['moved']!.quoteVerified, byId['moved']!.sourcePage),
        (true, 2),
      );
      expect(byId['fake']!.quoteVerified, isFalse);
      expect(byId['none']!.quoteVerified, isNull);
      expect(r.quoteCheck, (verified: 2, total: 3));
      // 저장했다 다시 읽어도 유지된다.
      expect(KnowledgeStructure.fromJson(r.toJson()).quoteCheck, (
        verified: 2,
        total: 3,
      ));
    });

    test('청크 경계에 걸친 인용도 찾는다', () {
      final doc = addDoc('강의', ['x']);
      appDb.db.execute('DELETE FROM chunk WHERE doc_id = ?', [doc.id]);
      const o = 50; // PdfIndexer.chunkOverlap
      final a = '${'가' * 100}경계에 걸친';
      final b = '${a.substring(a.length - o)} 인용문입니다';
      for (final t in [a, b]) {
        appDb.db.execute(
          'INSERT INTO chunk (doc_id, page_no, text, compact) VALUES (?, 1, ?, ?)',
          [doc.id, t, AppDb.compact(t)],
        );
      }
      final s = StructuredSearch(
        model: FakeModel(const []),
        appDb: appDb,
        engine: engine,
        store: store,
      );
      final r = s.verifyQuotes(
        KnowledgeStructure.fromJson({
          'structure': 'flow',
          'title': 't',
          'summary': '',
          'advice': null,
          'metrics': <Object?>[],
          'nodes': [node('q', doc: doc.id, page: 1, quote: '경계에 걸친 인용문')],
        }),
        const [],
      );
      expect(r.nodes.single.quoteVerified, isTrue);
    });

    test('일반 RAG는 질문 그대로 검색해 문장 답을 받는다', () async {
      final doc = addDoc('강의', ['관계없음', '경사하강법은 학습률이 중요하다']);
      final model = FakeModel([
        {'answer': '학습률이 중요합니다.'},
      ]);
      final a = await StructuredSearch(
        model: model,
        appDb: appDb,
        engine: engine,
        store: store,
      ).runBaseline('경사하강법 학습률', [doc]);

      expect(a.answer, '학습률이 중요합니다.');
      expect(a.excerpts.single.page, 2);
      expect(model.calls.single.user, contains('질문: 경사하강법 학습률'));
      expect(model.calls.single.fast, isFalse);
    });

    group('근거 선별', () {
      Map<String, Object?> planJson() => {
        'intent': 'concept',
        'structure': 'flow',
        'title': 't',
        'queries': ['학습률', '모멘텀'], // 각 10쪽, 합쳐 20개
        'use_course_records': false,
      };
      Map<String, Object?> flowJson() => {
        'structure': 'flow',
        'title': 't',
        'summary': '',
        'advice': null,
        'metrics': <Object?>[],
        'nodes': [node('a')],
      };
      // 후보 20개(선별 기준 14개를 넘는다).
      PdfDoc many() => addDoc('강의', [
        for (var i = 1; i <= 10; i++) '학습률 설명 $i번째 쪽',
        for (var i = 1; i <= 10; i++) '모멘텀 설명 $i번째 쪽',
      ]);

      test('후보가 많으면 작은 모델이 고른 조각만 고른 순서로 넘긴다', () async {
        final doc = many();
        final model = FakeModel([
          planJson(),
          {
            'keep': [3, 1, 99, 3, 2, 5, 4, 6, 7, 8, 9],
          },
          flowJson(),
        ]);
        final progress = <Progress>[];
        await StructuredSearch(
          model: model,
          appDb: appDb,
          engine: engine,
          store: store,
        ).run('학습률?', [doc], onProgress: progress.add);

        expect(model.calls, hasLength(3));
        expect(model.calls[1].fast, isTrue);
        expect(model.calls[1].user, contains('[20] 강의'));
        final structureUser = model.calls[2].user;
        final order = RegExp(
          r'\[문서 \d+ · 강의 · (\d+)쪽\]',
        ).allMatches(structureUser).map((m) => m.group(1)).toList();
        expect(order, hasLength(9)); // 잘못된 99와 중복 3은 버림
        final last = progress.last;
        expect(
          (last.found, last.kept, last.rerank),
          (20, 9, RerankOutcome.selected),
        );
      });

      test('선별이 실패하면 점수 순 14개로 계속한다', () async {
        final doc = many();
        final model = _ThrowOnSecond([planJson(), flowJson()]);
        final progress = <Progress>[];
        final r = await StructuredSearch(
          model: model,
          appDb: appDb,
          engine: engine,
          store: store,
        ).run('학습률?', [doc], onProgress: progress.add);

        expect(r.title, 't');
        expect(progress.last.rerank, RerankOutcome.failed);
        expect(progress.last.kept, StructuredSearch.maxExcerpts);
      });

      test('너무 적게 고르면(4개 미만) 점수 순으로 돌아간다', () async {
        final doc = many();
        final model = FakeModel([
          planJson(),
          {
            'keep': [1, 2],
          },
          flowJson(),
        ]);
        final progress = <Progress>[];
        await StructuredSearch(
          model: model,
          appDb: appDb,
          engine: engine,
          store: store,
        ).run('학습률?', [doc], onProgress: progress.add);
        expect(progress.last.rerank, RerankOutcome.failed);
      });

      test('후보가 적으면 선별을 부르지 않는다', () async {
        final doc = addDoc('강의', ['학습률 설명']);
        final model = FakeModel([planJson(), flowJson()]);
        final progress = <Progress>[];
        await StructuredSearch(
          model: model,
          appDb: appDb,
          engine: engine,
          store: store,
        ).run('학습률?', [doc], onProgress: progress.add);
        expect(model.calls, hasLength(2));
        expect(progress.last.rerank, RerankOutcome.skipped);
      });
    });

    test('고른 문서가 점수가 낮아도 범위 밖 문서에 밀려 빠지지 않는다', () {
      // 범위 밖 문서들이 검색어를 더 많이 담고 있어 전체에서 찾으면 상위를 다 차지한다.
      for (var i = 0; i < 8; i++) {
        addDoc('다른 강의 $i', ['학습률 학습률 학습률 학습률']);
      }
      final chosen = addDoc('고른 강의', ['경사하강법에서 학습률은 보폭이다']);
      final s = StructuredSearch(
        model: FakeModel(const []),
        appDb: appDb,
        engine: engine,
        store: store,
      );

      final ex = s.retrieve(['학습률'], [chosen]);

      expect(ex.map((e) => e.docTitle), ['고른 강의']);
    });

    test('여러 단어 검색어가 실패하면 단어별로 다시 찾는다', () {
      final doc = addDoc('강의', ['경사하강법은 학습률이 중요하다']);
      final s = StructuredSearch(
        model: FakeModel(const []),
        appDb: appDb,
        engine: engine,
        store: store,
      );

      final ex = s.retrieve(['학습률 뉴턴법'], [doc]);

      expect(ex.single.text, contains('학습률'));
    });

    test('자료에서 아무것도 못 찾으면 구조화를 부르지 않는다', () async {
      final doc = addDoc('강의', ['전혀 다른 내용']);
      final model = FakeModel([
        {
          'intent': 'concept',
          'structure': 'concept_map',
          'title': 't',
          'queries': ['경사하강법'],
          'use_course_records': false,
        },
      ]);

      await expectLater(
        StructuredSearch(
          model: model,
          appDb: appDb,
          engine: engine,
          store: store,
        ).run('경사하강법?', [doc]),
        throwsA(isA<PipelineException>()),
      );
      expect(model.calls, hasLength(1));
    });

    test('등록된 문서가 없으면 바로 안내한다', () async {
      final model = FakeModel(const []);
      await expectLater(
        StructuredSearch(
          model: model,
          appDb: appDb,
          engine: engine,
          store: store,
        ).run('질문', const []),
        throwsA(isA<PipelineException>()),
      );
      expect(model.calls, isEmpty);
    });
  });
}

/// 두 번째 호출(근거 선별)에서만 실패하는 모델.
class _ThrowOnSecond implements JsonModel {
  _ThrowOnSecond(this.replies);
  final List<Map<String, Object?>> replies;
  var _n = 0;
  var _i = 0;

  @override
  Future<Map<String, Object?>> complete({
    required String system,
    required String user,
    required Map<String, Object?> schema,
    required String effort,
    bool fast = false,
  }) async {
    if (++_n == 2) throw ClaudeException('일시 오류');
    return replies[_i++];
  }
}

/// 정해 둔 응답을 순서대로 돌려준다. 예외가 들어 있으면 그 차례에 던진다.
class _ScriptedModel implements JsonModel {
  _ScriptedModel(this.script, {this.onCall});
  final List<Object> script;
  final void Function()? onCall;
  var _i = 0;

  @override
  Future<Map<String, Object?>> complete({
    required String system,
    required String user,
    required Map<String, Object?> schema,
    required String effort,
    bool fast = false,
  }) async {
    onCall?.call();
    final next = script[_i++];
    if (next is Exception) throw next;
    return next as Map<String, Object?>;
  }
}
