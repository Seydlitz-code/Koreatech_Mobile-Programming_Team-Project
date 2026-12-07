import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_search_app/db.dart';
import 'package:pdf_search_app/indexer.dart';
import 'package:pdf_search_app/search.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late AppDb appDb;
  late PdfIndexer indexer;
  late SearchEngine engine;

  setUp(() {
    appDb = AppDb.inMemory();
    indexer = PdfIndexer(appDb);
    engine = SearchEngine(appDb);
  });

  tearDown(() => appDb.db.dispose());

  void addChunk(int docId, int pageNo, String text) {
    appDb.db.execute(
      'INSERT INTO chunk (doc_id, page_no, text, compact) VALUES (?, ?, ?, ?)',
      [docId, pageNo, text, AppDb.compact(text)],
    );
  }

  int folderId(FolderKind kind) =>
      appDb.db.select('SELECT id FROM folder WHERE kind = ?', [
            kind.name,
          ]).single['id']
          as int;
  int handbookId() => folderId(FolderKind.handbook);
  int lectureId() => folderId(FolderKind.lecture);

  int addFolder(String name) {
    appDb.db.execute("INSERT INTO folder (name, kind) VALUES (?, 'course')", [
      name,
    ]);
    return appDb.db.lastInsertRowId;
  }

  group('폴더 테이블', () {
    const oldDocument = '''
      CREATE TABLE document (
        id            INTEGER PRIMARY KEY AUTOINCREMENT,
        title         TEXT NOT NULL,
        file_path     TEXT NOT NULL,
        file_hash     TEXT NOT NULL UNIQUE,
        page_count    INTEGER NOT NULL DEFAULT 0,
        indexed_pages INTEGER NOT NULL DEFAULT 0''';

    /// 문서 제목 → 들어 있는 폴더 이름.
    Map<String, String> placed(Database raw) => {
      for (final r in raw.select(
        'SELECT d.title, f.name FROM document d '
        'JOIN folder f ON f.id = d.folder_id',
      ))
        r['title'] as String: r['name'] as String,
    };

    List<String> columns(Database raw) => [
      for (final c in raw.select('PRAGMA table_info(document)'))
        c['name'] as String,
    ];

    test('새 DB에는 기본 폴더 대학요람·강의 자료가 하나씩 있다', () {
      final rows = appDb.db.select('SELECT name, kind FROM folder ORDER BY id');
      expect(rows.map((r) => (r['name'], r['kind'])), [
        ('대학요람', 'handbook'),
        ('강의 자료', 'lecture'),
      ]);

      AppDb.forDatabase(appDb.db); // 다시 열어도 늘지 않는다.
      expect(appDb.db.select('SELECT * FROM folder').length, 2);
    });

    test('폴더가 없던 DB를 열면 기존 문서는 강의 자료가 된다', () {
      final raw = sqlite3.openInMemory();
      addTearDown(raw.dispose);
      raw.execute('''$oldDocument
        );
        INSERT INTO document (title, file_path, file_hash)
          VALUES ('옛 문서', '/a.pdf', 'h1');
      ''');

      AppDb.forDatabase(raw);
      AppDb.forDatabase(raw); // 다시 열어도 오류가 없다.

      expect(placed(raw), {'옛 문서': '강의 자료'});
      expect(raw.select('SELECT * FROM folder').length, 2);
    });

    test('글자 폴더 열이 있던 DB를 열면 같은 종류의 기본 폴더로 옮긴다', () {
      final raw = sqlite3.openInMemory();
      addTearDown(raw.dispose);
      raw.execute('''$oldDocument,
        folder        TEXT NOT NULL DEFAULT 'lecture'
        );
        INSERT INTO document (title, file_path, file_hash, folder) VALUES
          ('2026학년도 대학요람', '/h.pdf', 'h1', 'handbook'),
          ('머신러닝', '/l.pdf', 'h2', 'lecture'),
          ('이상한 값', '/x.pdf', 'h3', '???');
      ''');

      AppDb.forDatabase(raw);

      expect(placed(raw), {
        '2026학년도 대학요람': '대학요람',
        '머신러닝': '강의 자료',
        '이상한 값': '강의 자료',
      });
      expect(columns(raw), contains('folder_id'));
      expect(columns(raw), isNot(contains('folder')));

      // 옮긴 뒤 사용자가 바꾼 폴더는 다시 열어도 그대로다.
      raw.execute("INSERT INTO folder (name, kind) VALUES ('자료구조', 'course')");
      final course = raw.lastInsertRowId;
      raw.execute("UPDATE document SET folder_id = ? WHERE title = '머신러닝'", [
        course,
      ]);
      AppDb.forDatabase(raw);
      expect(placed(raw)['머신러닝'], '자료구조');
      expect(placed(raw)['2026학년도 대학요람'], '대학요람');
    });

    test('폴더를 정하지 않고 넣은 문서는 강의 자료에 들어간다', () {
      appDb.db.execute(
        "INSERT INTO document (title, file_path, file_hash) VALUES ('a', '/a', 'h')",
      );
      expect(
        appDb.db.select('SELECT folder_id FROM document').single['folder_id'],
        lectureId(),
      );
    });

    test('FolderKind.parse는 모르는 값을 사용자 폴더로 본다', () {
      expect(FolderKind.parse('handbook'), FolderKind.handbook);
      expect(FolderKind.parse('lecture'), FolderKind.lecture);
      expect(FolderKind.parse('course'), FolderKind.course);
      expect(FolderKind.parse('???'), FolderKind.course);
    });
  });

  group('PdfIndexer.upsertDocument', () {
    int folderOf(int id) =>
        appDb.db.select('SELECT folder_id FROM document WHERE id = ?', [
              id,
            ]).first['folder_id']
            as int;

    test('폴더를 주지 않으면 강의 자료, 주면 그 폴더와 제목으로 만든다', () {
      final course = addFolder('모바일프로그래밍');
      final a = indexer.upsertDocument('/a.pdf', 'h1');
      final b = indexer.upsertDocument(
        '/handbook_2026.pdf',
        'h2',
        title: '2026학년도 대학요람',
        folderId: handbookId(),
      );
      final c = indexer.upsertDocument('/c.pdf', 'h3', folderId: course);

      expect(folderOf(a), lectureId());
      expect(folderOf(b), handbookId());
      expect(folderOf(c), course);
      expect(
        appDb.db.select('SELECT title FROM document WHERE id = ?', [
          b,
        ]).first['title'],
        '2026학년도 대학요람',
      );
    });

    test('이미 있는 문서는 준 값만 바꾼다', () {
      final id = indexer.upsertDocument(
        '/a.pdf',
        'h1',
        title: '요람',
        folderId: handbookId(),
      );

      indexer.upsertDocument('/b.pdf', 'h1'); // 이어서 색인: 그대로
      expect(folderOf(id), handbookId());
      expect(
        appDb.db.select('SELECT title FROM document').first['title'],
        '요람',
      );

      indexer.upsertDocument('/b.pdf', 'h1', folderId: lectureId());
      expect(folderOf(id), lectureId());
    });

    test('새 파일이면 문서를 만든다', () {
      final id = indexer.upsertDocument('/a/강의자료.pdf', 'h1');
      final row = appDb.db.select('SELECT * FROM document WHERE id = ?', [
        id,
      ]).first;
      expect(row['title'], '강의자료');
      expect(row['file_path'], '/a/강의자료.pdf');
    });

    test('같은 파일을 다른 위치에서 다시 등록하면 같은 id에 경로만 갱신한다', () {
      final first = indexer.upsertDocument('/download/a.pdf', 'h1');
      final second = indexer.upsertDocument('/documents/a.pdf', 'h1');

      expect(second, first);
      expect(
        appDb.db.select('SELECT COUNT(*) AS n FROM document').first['n'],
        1,
      );
      expect(
        appDb.db.select('SELECT file_path FROM document').first['file_path'],
        '/documents/a.pdf',
      );
    });
  });

  group('SearchEngine.search', () {
    test('어순과 띄어쓰기가 달라도 찾는다', () {
      final doc = indexer.upsertDocument('/a.pdf', 'h1');
      addChunk(doc, 3, '이번 학기 공학 융합계열 학생은 실습실을 씁니다.');
      addChunk(doc, 4, '관계없는 내용');

      final hits = engine.search('융합 공학 계열');
      expect(hits.map((h) => h.pageNo), [3]);
    });

    test('docId를 주면 그 문서에서만 찾는다', () {
      final d1 = indexer.upsertDocument('/a.pdf', 'h1');
      final d2 = indexer.upsertDocument('/b.pdf', 'h2');
      addChunk(d1, 1, '공학 융합계열');
      addChunk(d2, 1, '공학 융합계열');

      expect(engine.search('공학 융합계열').length, 2);
      expect(engine.search('공학 융합계열', docId: d2).map((h) => h.docId), [d2]);
    });

    test('docIds를 주면 그 문서들에서만 찾고, 비어 있으면 아무것도 찾지 않는다', () {
      final d1 = indexer.upsertDocument('/a.pdf', 'h1');
      final d2 = indexer.upsertDocument('/b.pdf', 'h2');
      final d3 = indexer.upsertDocument('/c.pdf', 'h3');
      for (final d in [d1, d2, d3]) {
        addChunk(d, 1, '공학 융합계열');
      }

      expect(
        engine.search('공학 융합계열', docIds: [d1, d3]).map((h) => h.docId).toSet(),
        {d1, d3},
      );
      expect(engine.search('공학 융합계열', docIds: const []), isEmpty);
    });

    test('folderId를 주면 그 폴더의 문서에서만 찾는다', () {
      final courseFolder = addFolder('모바일프로그래밍');
      final lecture = indexer.upsertDocument('/a.pdf', 'h1');
      final handbook = indexer.upsertDocument(
        '/b.pdf',
        'h2',
        folderId: handbookId(),
      );
      final course = indexer.upsertDocument(
        '/c.pdf',
        'h3',
        folderId: courseFolder,
      );
      addChunk(lecture, 1, '졸업 이수 학점 안내');
      addChunk(handbook, 1, '졸업 이수 학점 규정');
      addChunk(course, 1, '이 과목과 졸업 이수 학점');

      List<int> ids(String q, {int? folderId, int? docId}) => [
        for (final h in engine.search(q, folderId: folderId, docId: docId))
          h.docId,
      ];

      // 긴 검색어(FTS)와 두 글자 검색어(LIKE) 모두 같은 조건을 쓴다.
      for (final q in ['졸업 이수 학점', '학점']) {
        expect(ids(q).toSet(), {lecture, handbook, course});
        expect(ids(q, folderId: handbookId()), [handbook]);
        expect(ids(q, folderId: lectureId()), [lecture]);
        expect(ids(q, folderId: courseFolder), [course]);
        expect(ids(q, folderId: courseFolder, docId: course), [course]);
        // 폴더와 파일이 어긋나면 결과가 없다.
        expect(ids(q, folderId: courseFolder, docId: lecture), isEmpty);
        // 빈 폴더, 없는 폴더.
        expect(ids(q, folderId: addFolder('빈 폴더 $q')), isEmpty);
        expect(ids(q, folderId: 9999), isEmpty);
      }
    });

    test('폴더·파일 조건은 후보를 자르기 전에 적용된다', () {
      final lecture = indexer.upsertDocument('/a.pdf', 'h1');
      final handbook = indexer.upsertDocument(
        '/b.pdf',
        'h2',
        folderId: handbookId(),
      );
      // 강의 자료에 더 잘 맞는 조각이 후보 상한보다 많다.
      appDb.db.execute('BEGIN');
      for (var i = 1; i <= SearchEngine.ftsLimit + 50; i++) {
        addChunk(lecture, i, '경사하강법 경사하강법 경사하강법');
      }
      appDb.db.execute('COMMIT');
      addChunk(handbook, 7, '${'다른 내용이 아주 길게 이어집니다. ' * 20}경사하강법');

      // 조건이 없으면 요람 조각은 후보 상한 밖으로 밀려난다.
      expect(engine.search('경사하강법', limit: 1000).map((h) => h.docId).toSet(), {
        lecture,
      });
      expect(
        engine
            .search('경사하강법', folderId: handbookId(), limit: 5)
            .map((h) => (h.docId, h.pageNo)),
        [(handbook, 7)],
      );
      expect(
        engine
            .search('경사하강법', docId: handbook, limit: 5)
            .map((h) => (h.docId, h.pageNo)),
        [(handbook, 7)],
      );
    });

    test('LIKE 특수문자(%, _)는 글자 그대로 찾는다', () {
      final doc = indexer.upsertDocument('/a.pdf', 'h1');
      addChunk(doc, 1, '전 품목 100% 할인');
      addChunk(doc, 2, '파일명은 a_b 형식');
      addChunk(doc, 3, '특수문자 없는 평범한 문장');

      expect(engine.search('%').map((h) => h.pageNo), [1]);
      expect(engine.search('_').map((h) => h.pageNo), [2]);
    });

    test('같은 페이지의 청크는 최고점 하나만 남긴다', () {
      final doc = indexer.upsertDocument('/a.pdf', 'h1');
      addChunk(doc, 1, '공학 그리고 아주 먼 곳의 융합계열');
      addChunk(doc, 1, '공학융합계열');

      final hits = engine.search('공학 융합계열');
      expect(hits.length, 1);
      expect(hits.single.snippet, '공학융합계열');
    });

    test('점수가 높은 결과가 먼저 온다', () {
      final doc = indexer.upsertDocument('/a.pdf', 'h1');
      addChunk(doc, 1, '공학${'x' * 100}융합계열');
      addChunk(doc, 2, '융합계열공학');

      expect(engine.search('공학 융합계열').map((h) => h.pageNo), [2, 1]);
    });

    test('FTS5 trigram 색인을 쓴다', () {
      expect(appDb.ftsAvailable, isTrue);
    });

    test('두 글자 검색어도 찾고, 긴 검색어와 섞어도 찾는다', () {
      final doc = indexer.upsertDocument('/a.pdf', 'h1');
      addChunk(doc, 1, '졸업 학점은 130학점입니다');
      addChunk(doc, 2, '모바일프로그래밍 선수과목: 자바');
      addChunk(doc, 3, '관계없는 내용');

      expect(engine.search('학점').map((h) => h.pageNo), [1]);
      expect(engine.search('모바일프로그래밍 선수').map((h) => h.pageNo), [2]);
    });

    test('따옴표와 FTS 문법 글자가 있어도 오류 없이 글자로 찾는다', () {
      final doc = indexer.upsertDocument('/a.pdf', 'h1');
      addChunk(doc, 1, 'say "hello" AND NEAR c++*');

      expect(engine.search('"hello"').map((h) => h.pageNo), [1]);
      expect(engine.search('AND NEAR').map((h) => h.pageNo), [1]);
      expect(engine.search('c++*').map((h) => h.pageNo), [1]);
    });

    test('색인 없던 DB를 다시 열면 기존 청크도 색인한다', () {
      final raw = appDb.db;
      final doc = indexer.upsertDocument('/a.pdf', 'h1');
      raw.execute('DROP TRIGGER chunk_fts_ai');
      raw.execute('DROP TRIGGER chunk_fts_ad');
      raw.execute('DROP TABLE chunk_fts');
      addChunk(doc, 1, '경사하강법과 학습률');

      final reopened = AppDb.forDatabase(raw);
      expect(reopened.ftsAvailable, isTrue);
      expect(SearchEngine(reopened).search('경사하강법').map((h) => h.pageNo), [1]);
    });

    test('문서를 지우면 색인에서도 빠진다', () {
      final doc = indexer.upsertDocument('/a.pdf', 'h1');
      addChunk(doc, 1, '경사하강법과 학습률');
      appDb.db.execute('DELETE FROM document WHERE id = ?', [doc]);

      expect(engine.search('경사하강법'), isEmpty);
      appDb.db.execute(
        "INSERT INTO chunk_fts(chunk_fts) VALUES ('integrity-check')",
      );
    });
  });
}
