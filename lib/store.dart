import 'dart:convert';

import 'ai/provider.dart';
import 'ai/quiz.dart';
import 'ai/structure.dart';
import 'db.dart';

/// 개념 이해도(자기 점검).
enum Understanding { known, unknown }

class CheckEntry {
  const CheckEntry(
    this.label,
    this.state,
    this.updatedAt, {
    this.docId,
    this.page,
    this.box = 0,
    DateTime? dueAt,
    this.source = 'self',
  }) : dueAt = dueAt ?? updatedAt;

  final String label;
  final Understanding state;
  final DateTime updatedAt;

  /// 표시한 개념의 근거 문서와 쪽. 모르면 null.
  final int? docId;
  final int? page;

  /// 복습 상자(0~4). 클수록 오래 기억한 것이고 다음 복습까지 간격이 길다.
  final int box;

  /// 다음 복습 시각.
  final DateTime dueAt;

  /// 'self'(스스로 표시) 또는 'quiz'(퀴즈 결과로 바뀜).
  final String source;

  String get key => AppDb.compact(label);
  bool isDue(DateTime now) => !dueAt.isAfter(now);
}

/// 퀴즈 한 문제 결과를 반영한 뒤의 변화(결과 화면에 보여 준다).
class ReviewChange {
  const ReviewChange(this.label, this.before, this.after, this.dueAt);
  final String label;
  final Understanding? before;
  final Understanding after;
  final DateTime dueAt;
}

class SavedMap {
  const SavedMap({
    required this.id,
    required this.question,
    required this.structure,
    required this.createdAt,
    this.docsKey = '',
  });

  final int id;
  final String question;
  final KnowledgeStructure structure;
  final DateTime createdAt;
  final String docsKey;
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
    _appDb.db.execute('''
      CREATE TABLE IF NOT EXISTS quiz_item (
        id            INTEGER PRIMARY KEY AUTOINCREMENT,
        concept_key   TEXT NOT NULL,
        concept_label TEXT NOT NULL,
        doc_id        INTEGER NOT NULL REFERENCES document(id) ON DELETE CASCADE,
        page_no       INTEGER NOT NULL,
        type          TEXT NOT NULL,
        question      TEXT NOT NULL,
        choices       TEXT NOT NULL,              -- JSON 배열
        answer        TEXT NOT NULL,
        explanation   TEXT NOT NULL,
        quote         TEXT NOT NULL,
        created_at    INTEGER NOT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_quiz_concept ON quiz_item(concept_key);
      CREATE TABLE IF NOT EXISTS quiz_attempt (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        item_id     INTEGER REFERENCES quiz_item(id) ON DELETE CASCADE,
        concept_key TEXT NOT NULL,
        correct     INTEGER NOT NULL,
        answered_at INTEGER NOT NULL
      );
    ''');
    _addColumn('course_record', 'credits', "REAL NOT NULL DEFAULT 0");
    _addColumn('course_record', 'category', "TEXT NOT NULL DEFAULT ''");
    _addColumn('saved_map', 'docs_key', "TEXT NOT NULL DEFAULT ''");
    _addColumn('concept_check', 'doc_id', 'INTEGER');
    _addColumn('concept_check', 'source_page', 'INTEGER');
    _addColumn('concept_check', 'box', 'INTEGER NOT NULL DEFAULT 0');
    _addColumn('concept_check', 'due_at', 'INTEGER NOT NULL DEFAULT 0');
    _addColumn('concept_check', 'source', "TEXT NOT NULL DEFAULT 'self'");
    // 문서를 지우면 점검 기록은 남기되 출처만 비운다(퀴즈가 지워진 문서를 찾지 않게).
    _appDb.db.execute('''
      UPDATE concept_check SET doc_id = NULL, source_page = NULL
       WHERE doc_id IS NOT NULL AND doc_id NOT IN (SELECT id FROM document);
      CREATE TRIGGER IF NOT EXISTS concept_check_doc_gone
      AFTER DELETE ON document BEGIN
        UPDATE concept_check SET doc_id = NULL, source_page = NULL
         WHERE doc_id = old.id;
      END;
    ''');
    _fillCheckSources();
  }

  /// 문서 연결이 없는 점검 행을 저장된 지도의 같은 이름 노드로 채운다
  /// (이전 버전에서 표시한 개념을 자료별로 묶기 위해).
  void _fillCheckSources() {
    final missing = {
      for (final r in _appDb.db.select(
        'SELECT key FROM concept_check WHERE doc_id IS NULL',
      ))
        r['key'] as String,
    };
    if (missing.isEmpty) return;
    for (final m in maps()) {
      for (final n in m.structure.nodes) {
        final key = AppDb.compact(n.label);
        if (n.sourceDocId == null || !missing.remove(key)) continue;
        _appDb.db.execute(
          'UPDATE concept_check SET doc_id = ?, source_page = ? WHERE key = ?',
          [n.sourceDocId, n.sourcePage, key],
        );
      }
      if (missing.isEmpty) return;
    }
  }

  /// 복습 상자별 다음 복습까지의 날 수.
  static const reviewDays = [0, 1, 3, 7, 14];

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

  /// 제공자별로 고른 모델. 저장된 게 없으면 기본 모델.
  AiModel modelFor(AiProvider p) => p.modelById(_get(p.modelSettingKey));
  void setModel(AiProvider p, AiModel m) => _set(p.modelSettingKey, m.id);

  /// 다른 서비스가 쓰는 설정 값(예: 기본 대학요람을 넣었는지).
  String? setting(String key) => _get(key);
  void setSetting(String key, String? value) => _set(key, value);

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

  /// [state]가 null이면 표시를 지운다. "모르겠어요"는 바로 복습 대상(상자 0),
  /// "알아요"는 일주일 뒤 한 번 확인(상자 3)으로 둔다.
  /// [docId]·[page]가 없으면 이전에 저장한 근거를 유지한다.
  void setUnderstanding(
    String label,
    Understanding? state, {
    int? docId,
    int? page,
    DateTime? now,
  }) {
    final key = AppDb.compact(label);
    if (state == null) {
      _appDb.db.execute('DELETE FROM concept_check WHERE key = ?', [key]);
      return;
    }
    final t = now ?? DateTime.now();
    final box = state == Understanding.known ? 3 : 0;
    _writeCheck(key, label, state, box, t, 'self', docId: docId, page: page);
  }

  void _writeCheck(
    String key,
    String label,
    Understanding state,
    int box,
    DateTime now,
    String source, {
    int? docId,
    int? page,
  }) {
    final due = now.add(Duration(days: reviewDays[box]));
    _appDb.db.execute(
      'INSERT INTO concept_check '
      '(key, label, state, updated_at, doc_id, source_page, box, due_at, source) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(key) DO UPDATE SET '
      'label = excluded.label, state = excluded.state, '
      'updated_at = excluded.updated_at, '
      'doc_id = COALESCE(excluded.doc_id, doc_id), '
      'source_page = COALESCE(excluded.source_page, source_page), '
      'box = excluded.box, due_at = excluded.due_at, source = excluded.source',
      [
        key,
        label,
        state.name,
        now.millisecondsSinceEpoch,
        docId,
        page,
        box,
        due.millisecondsSinceEpoch,
        source,
      ],
    );
  }

  /// 퀴즈 결과를 반영한다. 맞히면 상자가 하나 올라가 복습 간격이 늘고,
  /// "모르겠어요" 개념을 두 번 연속 맞히면(상자 2 이상) "알아요"로 바꾼다.
  /// 틀리면 상자 0, "모르겠어요", 다음 날 복습.
  ReviewChange recordQuizResult(
    String label,
    bool correct, {
    int? docId,
    int? page,
    DateTime? now,
  }) {
    final t = now ?? DateTime.now();
    final key = AppDb.compact(label);
    final cur = checks().where((c) => c.key == key).firstOrNull;
    final before = cur?.state;
    final Understanding after;
    final int box;
    final DateTime due;
    if (correct) {
      box = ((cur?.box ?? 0) + 1).clamp(0, reviewDays.length - 1);
      after = before == Understanding.known || box >= 2
          ? Understanding.known
          : Understanding.unknown;
      due = t.add(Duration(days: reviewDays[box]));
    } else {
      box = 0;
      after = Understanding.unknown;
      due = t.add(const Duration(days: 1));
    }
    _writeCheck(
      key,
      cur?.label ?? label,
      after,
      box,
      t,
      'quiz',
      docId: docId,
      page: page,
    );
    if (!correct) {
      _appDb.db.execute('UPDATE concept_check SET due_at = ? WHERE key = ?', [
        due.millisecondsSinceEpoch,
        key,
      ]);
    }
    return ReviewChange(cur?.label ?? label, before, after, due);
  }

  /// 최근에 표시한 순.
  List<CheckEntry> checks() => [
    for (final r in _appDb.db.select(
      'SELECT label, state, updated_at, doc_id, source_page, box, due_at, source '
      'FROM concept_check ORDER BY updated_at DESC, label',
    ))
      CheckEntry(
        r['label'] as String,
        Understanding.values.byName(r['state'] as String),
        DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
        docId: r['doc_id'] as int?,
        page: r['source_page'] as int?,
        box: r['box'] as int,
        // 이전 버전 행(due_at 0)은 표시한 시각을 복습 시각으로 본다.
        dueAt: (r['due_at'] as int) == 0
            ? null
            : DateTime.fromMillisecondsSinceEpoch(r['due_at'] as int),
        source: r['source'] as String,
      ),
  ];

  /// 지금 복습할 개념. 모르는 개념이 먼저, 오래 밀린 순.
  List<CheckEntry> dueChecks([DateTime? now]) {
    final t = now ?? DateTime.now();
    return checks().where((c) => c.isDue(t)).toList()..sort((a, b) {
      if (a.state != b.state) return a.state == Understanding.unknown ? -1 : 1;
      return a.dueAt.compareTo(b.dueAt);
    });
  }

  // ---- 퀴즈 ----

  int saveQuizItem(QuizQuestion q) {
    _appDb.db.execute(
      'INSERT INTO quiz_item (concept_key, concept_label, doc_id, page_no, type, '
      'question, choices, answer, explanation, quote, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        AppDb.compact(q.concept),
        q.concept,
        q.docId,
        q.page,
        q.type.name,
        q.question,
        jsonEncode(q.choices),
        q.answer,
        q.explanation,
        q.quote,
        DateTime.now().millisecondsSinceEpoch,
      ],
    );
    return _appDb.db.lastInsertRowId;
  }

  /// [concepts]에 대해 저장된 문제.
  List<QuizQuestion> quizItems(List<String> concepts) {
    final keys = {for (final c in concepts) AppDb.compact(c)};
    if (keys.isEmpty) return const [];
    final rows = _appDb.db.select(
      'SELECT * FROM quiz_item WHERE concept_key IN '
      '(${List.filled(keys.length, '?').join(', ')}) ORDER BY id',
      keys.toList(),
    );
    return [
      for (final r in rows)
        QuizQuestion(
          id: r['id'] as int,
          concept: r['concept_label'] as String,
          type: QuizType.values.byName(r['type'] as String),
          question: r['question'] as String,
          choices: (jsonDecode(r['choices'] as String) as List).cast<String>(),
          answer: r['answer'] as String,
          explanation: r['explanation'] as String,
          quote: r['quote'] as String,
          docId: r['doc_id'] as int,
          page: r['page_no'] as int,
        ),
    ];
  }

  /// "이 문제 이상해요": 다시 내지 않는다.
  void deleteQuizItem(int id) =>
      _appDb.db.execute('DELETE FROM quiz_item WHERE id = ?', [id]);

  /// 점검 기록 하나를 [prev] 상태로 되돌린다. [prev]가 null이면 지운다.
  /// 신고한 퀴즈 문제의 답을 없던 일로 만들 때 쓴다.
  void restoreCheck(String label, CheckEntry? prev) {
    final key = AppDb.compact(label);
    if (prev == null) {
      _appDb.db.execute('DELETE FROM concept_check WHERE key = ?', [key]);
      return;
    }
    _appDb.db.execute(
      'INSERT OR REPLACE INTO concept_check '
      '(key, label, state, updated_at, doc_id, source_page, box, due_at, source) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        key,
        prev.label,
        prev.state.name,
        prev.updatedAt.millisecondsSinceEpoch,
        prev.docId,
        prev.page,
        prev.box,
        prev.dueAt.millisecondsSinceEpoch,
        prev.source,
      ],
    );
  }

  /// [label]의 현재 점검 기록.
  CheckEntry? checkOf(String label) {
    final key = AppDb.compact(label);
    return checks().where((c) => c.key == key).firstOrNull;
  }

  /// 퀴즈 답 하나를 기록하고 이해도·복습 일정을 바꾼다.
  ReviewChange answerQuiz(QuizQuestion q, bool correct, {DateTime? now}) {
    final t = now ?? DateTime.now();
    _appDb.db.execute(
      // 지워진 문제(신고)를 가리키면 item_id 없이 남긴다.
      'INSERT INTO quiz_attempt (item_id, concept_key, correct, answered_at) '
      'VALUES ((SELECT id FROM quiz_item WHERE id = ?), ?, ?, ?)',
      [
        q.id,
        AppDb.compact(q.concept),
        correct ? 1 : 0,
        t.millisecondsSinceEpoch,
      ],
    );
    return recordQuizResult(
      q.concept,
      correct,
      docId: q.docId,
      page: q.page,
      now: t,
    );
  }

  // ---- 저장된 지도 ----

  /// 같은 질문(띄어쓰기·대소문자 무시)의 이전 결과는 지우고 새로 저장한다.
  /// [docsKey]는 만들 때 쓴 자료 목록의 표시([docsKeyOf])로, 자료가 바뀌면 재사용하지 않는다.
  int saveMap(String question, KnowledgeStructure s, {String docsKey = ''}) {
    for (final id in _sameQuestion(question, docsKey: docsKey)) {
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
      'SELECT id, question, json, created_at, docs_key FROM saved_map '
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
            docsKey: r['docs_key'] as String,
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
