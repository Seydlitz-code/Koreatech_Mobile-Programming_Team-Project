import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

/// 자료함 폴더 종류.
enum FolderKind {
  /// 대학요람(기본 폴더).
  handbook,

  /// 강의 자료(기본 폴더). 폴더를 정하지 않은 문서가 들어간다.
  lecture,

  /// 사용자가 강의명으로 만든 폴더.
  course;

  /// DB에 저장된 값을 종류로 바꾼다. 모르는 값은 사용자 폴더로 본다.
  static FolderKind parse(Object? value) =>
      values.where((k) => k.name == value).firstOrNull ?? course;
}

/// 자료함 폴더 한 개. 문서는 폴더 하나에만 들어간다.
class DocFolder {
  const DocFolder({required this.id, required this.name, required this.kind});

  final int id;

  /// 화면에 보여 줄 이름.
  final String name;
  final FolderKind kind;

  /// 기본 폴더(대학요람, 강의 자료)는 이름을 바꾸거나 지울 수 없다.
  bool get isBuiltIn => kind != FolderKind.course;
}

/// SQLite 래퍼.
///
/// 검색 후보는 `chunk.compact`(공백 제거 + 소문자)에 건 FTS5(trigram) 색인으로 찾고,
/// 순위는 Dart 점수([SearchEngine.scoreCompact])로 정한다. trigram은 3글자 미만을
/// 찾지 못하므로 짧은 검색어는 LIKE로 찾는다. FTS5를 쓸 수 없는 SQLite면
/// [ftsAvailable]이 false이고 모든 검색이 LIKE로 동작한다.
class AppDb {
  AppDb._(this.db, {required this.ftsAvailable});
  final Database db;

  /// FTS5 trigram 색인을 쓸 수 있는지.
  final bool ftsAvailable;

  static Future<AppDb> open() async {
    final dir = await getApplicationDocumentsDirectory();
    return AppDb.forDatabase(sqlite3.open(p.join(dir.path, 'pdf_search.db')));
  }

  /// 메모리 DB. 테스트용.
  factory AppDb.inMemory() => AppDb.forDatabase(sqlite3.openInMemory());

  /// 이미 열린 [db]에 스키마를 만들고 감싼다.
  factory AppDb.forDatabase(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS folder (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        name       TEXT NOT NULL,
        kind       TEXT NOT NULL,                  -- FolderKind.name
        created_at INTEGER NOT NULL DEFAULT 0
      );
      CREATE TABLE IF NOT EXISTS document (
        id            INTEGER PRIMARY KEY AUTOINCREMENT,
        title         TEXT NOT NULL,
        file_path     TEXT NOT NULL,
        file_hash     TEXT NOT NULL UNIQUE,
        page_count    INTEGER NOT NULL DEFAULT 0,
        indexed_pages INTEGER NOT NULL DEFAULT 0,  -- 중단/재개용
        folder_id     INTEGER REFERENCES folder(id) -- 비워서 넣으면 강의 자료
      );
      CREATE TABLE IF NOT EXISTS chunk (
        id       INTEGER PRIMARY KEY AUTOINCREMENT,
        doc_id   INTEGER NOT NULL REFERENCES document(id) ON DELETE CASCADE,
        page_no  INTEGER NOT NULL,                 -- 1부터 시작
        text     TEXT NOT NULL,                    -- 원문 (미리보기용)
        compact  TEXT NOT NULL                     -- 공백 제거 + 소문자 (검색용)
      );
      CREATE INDEX IF NOT EXISTS idx_chunk_doc ON chunk(doc_id, page_no);
    ''');
    _setUpFolders(db);
    db.execute('PRAGMA foreign_keys = ON;');
    return AppDb._(db, ftsAvailable: _setUpFts(db));
  }

  /// 기본 폴더 이름.
  static const builtInFolders = {
    FolderKind.handbook: '대학요람',
    FolderKind.lecture: '강의 자료',
  };

  /// 기본 폴더 두 개를 만들고 모든 문서가 폴더를 갖게 한다. 여러 번 불러도 된다.
  ///
  /// 옛 DB 두 가지를 옮긴다.
  ///  - 폴더가 없던 DB: 문서는 모두 강의 자료.
  ///  - `document.folder`('handbook'/'lecture') 글자 열이 있던 DB: 같은 종류의 기본 폴더.
  static void _setUpFolders(Database db) {
    for (final e in builtInFolders.entries) {
      db.execute(
        'INSERT INTO folder (name, kind) '
        'SELECT ?, ? WHERE NOT EXISTS (SELECT 1 FROM folder WHERE kind = ?)',
        [e.value, e.key.name, e.key.name],
      );
    }
    bool has(String column) => db
        .select('PRAGMA table_info(document)')
        .any((c) => c['name'] == column);
    if (!has('folder_id')) {
      db.execute(
        'ALTER TABLE document ADD COLUMN folder_id INTEGER REFERENCES folder(id)',
      );
    }
    // 휴지통: 값이 있으면 삭제된 문서(복원 전까지 검색·목록에서 뺀다).
    if (!has('deleted_at')) {
      db.execute('ALTER TABLE document ADD COLUMN deleted_at INTEGER');
    }
    if (has('folder')) {
      db.execute(
        'UPDATE document SET folder_id = '
        '(SELECT id FROM folder WHERE kind = document.folder) '
        'WHERE folder_id IS NULL',
      );
      try {
        db.execute('ALTER TABLE document DROP COLUMN folder');
      } on SqliteException {
        // 열을 지울 수 없는 SQLite면 남겨 둔다(더는 쓰지 않는다).
      }
    }
    db.execute(
      'UPDATE document SET folder_id = '
      "(SELECT id FROM folder WHERE kind = 'lecture') "
      'WHERE folder_id IS NULL '
      'OR folder_id NOT IN (SELECT id FROM folder)',
    );
    // 폴더를 정하지 않고 넣은 문서는 강의 자료에 둔다.
    db.execute('''
      CREATE TRIGGER IF NOT EXISTS document_default_folder
      AFTER INSERT ON document WHEN new.folder_id IS NULL BEGIN
        UPDATE document
          SET folder_id = (SELECT id FROM folder WHERE kind = 'lecture')
          WHERE id = new.id;
      END;
    ''');
  }

  /// chunk와 같이 움직이는 FTS5 색인을 만든다. 처음 만들 때는 기존 청크를 한 번에 넣는다.
  static bool _setUpFts(Database db) {
    try {
      final existed = db
          .select("SELECT 1 FROM sqlite_master WHERE name = 'chunk_fts'")
          .isNotEmpty;
      db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS chunk_fts USING fts5(
          compact, content='chunk', content_rowid='id', tokenize='trigram');
        CREATE TRIGGER IF NOT EXISTS chunk_fts_ai AFTER INSERT ON chunk BEGIN
          INSERT INTO chunk_fts(rowid, compact) VALUES (new.id, new.compact);
        END;
        CREATE TRIGGER IF NOT EXISTS chunk_fts_ad AFTER DELETE ON chunk BEGIN
          INSERT INTO chunk_fts(chunk_fts, rowid, compact)
            VALUES ('delete', old.id, old.compact);
        END;
      ''');
      if (!existed) {
        db.execute("INSERT INTO chunk_fts(chunk_fts) VALUES ('rebuild')");
      }
      return true;
    } on SqliteException {
      return false;
    }
  }

  /// 공백을 모두 제거하고 소문자로 만든다.
  /// "융합 계열" / "융합계열" 같은 띄어쓰기 차이를 없애는 핵심 함수.
  static String compact(String s) =>
      s.replaceAll(RegExp(r'\s+'), '').toLowerCase();
}
