import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pdf_search_app/ai/claude_client.dart';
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
  final calls = <({String system, String user, String effort})>[];

  @override
  Future<Map<String, Object?>> complete({
    required String system,
    required String user,
    required Map<String, Object?> schema,
    required String effort,
  }) async {
    calls.add((system: system, user: user, effort: effort));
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
        Stage.structure,
        Stage.render,
      ]);
      expect(result.kind, StructureKind.roadmap);
      expect(model.calls.map((c) => c.effort), ['low', 'medium']);
      final user = model.calls[1].user;
      expect(user, contains('[문서 ${doc.id} · 대학요람 2021 · 2쪽]'));
      expect(user, isNot(contains('관계없는 쪽')));
      expect(user, contains('객체지향 프로그래밍 (A0)'));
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
