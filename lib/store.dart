import 'dart:convert';

import 'ai/provider.dart';
import 'ai/structure.dart';
import 'db.dart';

/// 개념 이해도(자기 점검).
enum Understanding { known, unknown }

class CheckEntry {
  const CheckEntry(this.label, this.state, this.updatedAt);
  final String label;
  final Understanding state;
  final DateTime updatedAt;
}

class SavedMap {
  const SavedMap({
    required this.id,
    required this.question,
    required this.structure,
    required this.createdAt,
  });

  final int id;
  final String question;
  final KnowledgeStructure structure;
  final DateTime createdAt;
}

/// 내가 들은 과목(수강 계획·로드맵에서 이수 여부 판단용).
class CourseRecord {
  const CourseRecord({
    required this.id,
    required this.name,
    required this.grade,
    required this.term,
    this.credits = 0,
    this.category = '',
  });

  final int id;
  final String name;

  /// 학점. 모르면 0.
  final double credits;

  /// 이수구분(전공필수, 전공선택, 교양필수, 교양선택, 일반선택). 모르면 빈 문자열.
  final String category;

  /// 학점을 딴 과목인지. 수강 중(성적 없음), F, NP는 아니다.
  bool get passed =>
      grade.isNotEmpty && !grade.startsWith('F') && grade != 'NP';

  /// A+, B0, F 등. 수강 중이면 빈 문자열.
  final String grade;

  /// "2학년 1학기" 같은 자유 형식.
  final String term;
}

/// 앱 설정, 자기 점검, 저장된 지도, 이수 내역을 SQLite에 보관한다.
class AppStore {
  AppStore(this._appDb) {
    _appDb.db.execute('''
      CREATE TABLE IF NOT EXISTS setting (
        key   TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS concept_check (
        key        TEXT PRIMARY KEY,           -- compact(label)
        label      TEXT NOT NULL,
        state      TEXT NOT NULL,              -- known / unknown
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS saved_map (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        question   TEXT NOT NULL,
        json       TEXT NOT NULL,
        created_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS course_record (
        id    INTEGER PRIMARY KEY AUTOINCREMENT,
        name  TEXT NOT NULL,
        grade TEXT NOT NULL DEFAULT '',
        term  TEXT NOT NULL DEFAULT ''
      );
    ''');
    // 이전 버전 DB에 없던 칸을 더한다.
    _addColumn('course_record', 'credits', "REAL NOT NULL DEFAULT 0");
    _addColumn('course_record', 'category', "TEXT NOT NULL DEFAULT ''");
    _addColumn('saved_map', 'docs_key', "TEXT NOT NULL DEFAULT ''");
  }

  void _addColumn(String table, String column, String type) {
    final cols = _appDb.db.select('PRAGMA table_info($table)');
    if (cols.any((c) => c['name'] == column)) return;
    _appDb.db.execute('ALTER TABLE $table ADD COLUMN $column $type');
  }

  /// 이수구분 선택지.
  static const categories = ['전공필수', '전공선택', '교양필수', '교양선택', '일반선택'];

  final AppDb _appDb;

  // ---- 설정 ----

  static const _provider = 'ai_provider';

  /// 질문 처리에 쓸 AI 제공자. 기본은 Anthropic.
  AiProvider get provider =>
      AiProvider.values.where((p) => p.name == _get(_provider)).firstOrNull ??
      AiProvider.anthropic;
  set provider(AiProvider p) => _set(_provider, p.name);

  /// 제공자별 키. 제공자를 바꿔도 다른 쪽 키는 남는다.
  String? keyFor(AiProvider p) => _get(p.settingKey);
  void setKey(AiProvider p, String? key) => _set(p.settingKey, key);

  /// 지금 선택한 제공자의 키.
  String? get apiKey => keyFor(provider);
  set apiKey(String? v) => setKey(provider, v);

  String? _get(String key) {
    final rows = _appDb.db.select('SELECT value FROM setting WHERE key = ?', [
      key,
    ]);
    if (rows.isEmpty) return null;
    final v = rows.first['value'] as String;
    return v.isEmpty ? null : v;
  }

  void _set(String key, String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) {
      _appDb.db.execute('DELETE FROM setting WHERE key = ?', [key]);
    } else {
      _appDb.db.execute(
        'INSERT INTO setting (key, value) VALUES (?, ?) '
        'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
        [key, v],
      );
    }
  }

  // ---- 자기 점검 ----

  /// 같은 개념이면 띄어쓰기·대소문자가 달라도 하나로 본다.
  Understanding? understanding(String label) {
    final rows = _appDb.db.select(
      'SELECT state FROM concept_check WHERE key = ?',
      [AppDb.compact(label)],
    );
    if (rows.isEmpty) return null;
    return Understanding.values.byName(rows.first['state'] as String);
  }

  /// [state]가 null이면 표시를 지운다.
  void setUnderstanding(String label, Understanding? state) {
    final key = AppDb.compact(label);
    if (state == null) {
      _appDb.db.execute('DELETE FROM concept_check WHERE key = ?', [key]);
      return;
    }
    _appDb.db.execute(
      'INSERT INTO concept_check (key, label, state, updated_at) '
      'VALUES (?, ?, ?, ?) ON CONFLICT(key) DO UPDATE SET '
      'label = excluded.label, state = excluded.state, '
      'updated_at = excluded.updated_at',
      [key, label, state.name, DateTime.now().millisecondsSinceEpoch],
    );
  }

  /// 최근에 표시한 순.
  List<CheckEntry> checks() => [
    for (final r in _appDb.db.select(
      'SELECT label, state, updated_at FROM concept_check '
      'ORDER BY updated_at DESC, label',
    ))
      CheckEntry(
        r['label'] as String,
        Understanding.values.byName(r['state'] as String),
        DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
      ),
  ];

  // ---- 저장된 지도 ----

  /// 같은 질문(띄어쓰기·대소문자 무시)의 이전 결과는 지우고 새로 저장한다.
  /// [docsKey]는 만들 때 쓴 자료 목록의 표시([docsKeyOf])로, 자료가 바뀌면 재사용하지 않는다.
  int saveMap(String question, KnowledgeStructure s, {String docsKey = ''}) {
    for (final id in _sameQuestion(question)) {
      deleteMap(id);
    }
    _appDb.db.execute(
      'INSERT INTO saved_map (question, json, created_at, docs_key) '
      'VALUES (?, ?, ?, ?)',
      [
        question,
        jsonEncode(s.toJson()),
        DateTime.now().millisecondsSinceEpoch,
        docsKey,
      ],
    );
    return _appDb.db.lastInsertRowId;
  }

  /// 같은 질문을 같은 자료로 만든 결과가 있으면 돌려준다(API를 다시 부르지 않기 위해).
  SavedMap? findMap(String question, String docsKey) {
    final ids = _sameQuestion(question, docsKey: docsKey).toSet();
    return maps().where((m) => ids.contains(m.id)).firstOrNull;
  }

  Iterable<int> _sameQuestion(String question, {String? docsKey}) sync* {
    final key = AppDb.compact(question);
    for (final r in _appDb.db.select(
      'SELECT id, question, docs_key FROM saved_map',
    )) {
      if (AppDb.compact(r['question'] as String) != key) continue;
      if (docsKey != null && r['docs_key'] != docsKey) continue;
      yield r['id'] as int;
    }
  }

  /// 자료 목록이 같은지 비교하는 표시. 문서가 추가·삭제되거나 색인이 늘면 달라진다.
  static String docsKeyOf(Iterable<({int id, int pages})> docs) {
    final parts = [for (final d in docs) '${d.id}:${d.pages}']..sort();
    return parts.join(',');
  }

  /// 최근 것부터. 읽을 수 없는 행(형식 변경 등)은 건너뛴다.
  List<SavedMap> maps({int? limit}) {
    final rows = _appDb.db.select(
      'SELECT id, question, json, created_at FROM saved_map '
      'ORDER BY created_at DESC, id DESC${limit != null ? ' LIMIT ?' : ''}',
      [?limit],
    );
    final out = <SavedMap>[];
    for (final r in rows) {
      try {
        out.add(
          SavedMap(
            id: r['id'] as int,
            question: r['question'] as String,
            structure: KnowledgeStructure.fromJson(
              (jsonDecode(r['json'] as String) as Map).cast<String, Object?>(),
            ),
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              r['created_at'] as int,
            ),
          ),
        );
      } on Object {
        continue;
      }
    }
    return out;
  }

  void deleteMap(int id) =>
      _appDb.db.execute('DELETE FROM saved_map WHERE id = ?', [id]);

  // ---- 이수 내역 ----

  List<CourseRecord> courses() => [
    for (final r in _appDb.db.select(
      'SELECT id, name, grade, term, credits, category FROM course_record '
      'ORDER BY id',
    ))
      CourseRecord(
        id: r['id'] as int,
        name: r['name'] as String,
        grade: r['grade'] as String,
        term: r['term'] as String,
        credits: (r['credits'] as num).toDouble(),
        category: r['category'] as String,
      ),
  ];

  void addCourse(
    String name, {
    String grade = '',
    String term = '',
    double credits = 0,
    String category = '',
  }) {
    final n = name.trim();
    if (n.isEmpty) return;
    _appDb.db.execute(
      'INSERT INTO course_record (name, grade, term, credits, category) '
      'VALUES (?, ?, ?, ?, ?)',
      [n, grade.trim().toUpperCase(), term.trim(), credits, category.trim()],
    );
  }

  void removeCourse(int id) =>
      _appDb.db.execute('DELETE FROM course_record WHERE id = ?', [id]);
}
