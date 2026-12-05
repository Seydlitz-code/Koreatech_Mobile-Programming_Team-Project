import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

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
      CREATE TABLE IF NOT EXISTS document (
        id            INTEGER PRIMARY KEY AUTOINCREMENT,
        title         TEXT NOT NULL,
        file_path     TEXT NOT NULL,
        file_hash     TEXT NOT NULL UNIQUE,
        page_count    INTEGER NOT NULL DEFAULT 0,
        indexed_pages INTEGER NOT NULL DEFAULT 0   -- 중단/재개용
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
    db.execute('PRAGMA foreign_keys = ON;');
    return AppDb._(db, ftsAvailable: _setUpFts(db));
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
