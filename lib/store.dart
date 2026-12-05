import 'dart:convert';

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
  });

  final int id;
  final String name;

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
  }

  final AppDb _appDb;

  // ---- 설정 ----

  static const _apiKey = 'anthropic_api_key';

  String? get apiKey => _get(_apiKey);
  set apiKey(String? v) => _set(_apiKey, v);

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

  int saveMap(String question, KnowledgeStructure s) {
    _appDb.db.execute(
      'INSERT INTO saved_map (question, json, created_at) VALUES (?, ?, ?)',
      [question, jsonEncode(s.toJson()), DateTime.now().millisecondsSinceEpoch],
    );
    return _appDb.db.lastInsertRowId;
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
      'SELECT id, name, grade, term FROM course_record ORDER BY id',
    ))
      CourseRecord(
        id: r['id'] as int,
        name: r['name'] as String,
        grade: r['grade'] as String,
        term: r['term'] as String,
      ),
  ];

  void addCourse(String name, {String grade = '', String term = ''}) {
    final n = name.trim();
    if (n.isEmpty) return;
    _appDb.db.execute(
      'INSERT INTO course_record (name, grade, term) VALUES (?, ?, ?)',
      [n, grade.trim().toUpperCase(), term.trim()],
    );
  }

  void removeCourse(int id) =>
      _appDb.db.execute('DELETE FROM course_record WHERE id = ?', [id]);
}
