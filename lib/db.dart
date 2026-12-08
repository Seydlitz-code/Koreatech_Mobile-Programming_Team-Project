// [파일] lib/db.dart
// [역할] SQLite DB를 열고 폴더·문서·청크 테이블과 FTS5(trigram) 검색 색인을 만든다.
//        자료함 폴더 종류(FolderKind)·폴더(DocFolder)와 검색용 문자열 정규화(compact)도 여기 있다.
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
  /// [기능] folder.kind 문자열을 FolderKind로 바꾸고, 모르는 값이면 course를 돌려준다.
  /// [UI/UX] 옛 DB나 이상한 값이 있어도 자료함 폴더 목록이 깨지지 않고 보이게 한다.
  /// [이전] PdfLibrary.folders()
  /// [이후] 없음(값만 돌려준다)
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
  /// [기능] 폴더 종류가 course가 아니면(기본 폴더면) true를 돌려준다.
  /// [UI/UX] 기본 폴더에는 이름 바꾸기·삭제 메뉴를 숨기고 잘못된 조작을 막는다.
  /// [이전] PdfLibrary.renameFolder(), PdfLibrary.deleteFolder(), 문서 탭 폴더 목록(document_tab.dart)
  /// [이후] 없음(값만 돌려준다)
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

  /// [기능] 앱 문서 폴더의 pdf_search.db 파일을 열고 스키마를 준비한 AppDb를 돌려준다.
  /// [UI/UX] 앱을 다시 켜도 넣어 둔 PDF와 색인, 학습 기록이 그대로 남아 있게 한다.
  /// [이전] main()
  /// [이후] AppDb.forDatabase()
  static Future<AppDb> open() async {
    final dir = await getApplicationDocumentsDirectory();
    return AppDb.forDatabase(sqlite3.open(p.join(dir.path, 'pdf_search.db')));
  }

  /// 메모리 DB. 테스트용.
  /// [기능] 메모리 SQLite를 열어 스키마를 만든 AppDb를 돌려준다.
  /// [UI/UX] 없음(테스트 전용)
  /// [이전] 테스트 코드(test/)
  /// [이후] AppDb.forDatabase()
  factory AppDb.inMemory() => AppDb.forDatabase(sqlite3.openInMemory());

  /// 이미 열린 [db]에 스키마를 만들고 감싼다.
  /// [기능] folder·document·chunk 테이블과 색인을 만들고 폴더 이전·FTS 준비 후 AppDb로 감싼다.
  /// [UI/UX] 처음 실행이든 옛 버전 DB든 자료함·검색이 바로 동작하게 한다.
  /// [이전] AppDb.open(), AppDb.inMemory()
  /// [이후] db.execute(CREATE TABLE ...), AppDb._setUpFolders(), AppDb._setUpFts()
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
  /// [기능] 기본 폴더 행을 넣고 folder_id·deleted_at 열을 보강하며, 옛 folder 열을 옮기고
  ///        폴더 없는 문서를 강의 자료로 보내는 트리거를 만든다.
  /// [UI/UX] 업데이트 후에도 기존 문서가 알맞은 폴더에 보이고, 휴지통 기능이 동작하게 한다.
  /// [이전] AppDb.forDatabase()
  /// [이후] db.execute(INSERT/ALTER/UPDATE/CREATE TRIGGER), db.select(PRAGMA table_info)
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
  /// [기능] chunk_fts 가상 테이블과 삽입·삭제 동기화 트리거를 만들고, 새로 만들었으면 rebuild한다.
  ///        FTS5를 못 쓰면 false를 돌려준다.
  /// [UI/UX] 검색 후보를 색인으로 찾게 해 자료가 많아도 검색 결과가 빨리 뜨게 한다.
  /// [이전] AppDb.forDatabase()
  /// [이후] db.select(sqlite_master), db.execute(CREATE VIRTUAL TABLE/TRIGGER, rebuild)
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
  /// [기능] 문자열에서 공백을 지우고 소문자로 바꾼 결과를 돌려준다.
  /// [UI/UX] 띄어쓰기·대소문자가 달라도 같은 단어로 검색·비교되게 한다.
  /// [이전] SearchEngine.search(), PdfIndexer(청크 저장), AppStore(개념 키) 등
  /// [이후] 없음(값만 돌려준다)
  static String compact(String s) =>
      s.replaceAll(RegExp(r'\s+'), '').toLowerCase();
}
