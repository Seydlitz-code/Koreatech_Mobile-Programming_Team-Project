// [파일] lib/store.dart
// [역할] 앱 설정(AI 제공자·키·모델), 개념 자기 점검과 복습 일정, 퀴즈 문제·풀이 기록, 저장된 지도,
//        이수 내역을 SQLite에 보관하고 읽어 주는 저장소(AppStore)와 그 데이터 클래스들.
import 'dart:convert';

import 'ai/provider.dart';
import 'ai/quiz.dart';
import 'ai/structure.dart';
import 'db.dart';

/// 개념 이해도(자기 점검).
enum Understanding { known, unknown }

/// [클래스] 개념 하나의 자기 점검 기록(이해도, 근거 문서·쪽, 복습 상자, 다음 복습 시각, 출처).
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

  /// [기능] 개념 이름을 compact해 비교용 키로 돌려준다.
  /// [UI/UX] 띄어쓰기가 다른 같은 개념이 한 기록으로 묶인다.
  /// [이전] LearnerContext.of(), AppStore.recordQuizResult(), AppStore.checkOf()
  /// [이후] AppDb.compact()
  String get key => AppDb.compact(label);

  /// [기능] 다음 복습 시각이 now 이전이거나 같으면 true.
  /// [UI/UX] 점검 탭에서 지금 복습할 개념을 골라 위에 보여 준다.
  /// [이전] CheckTab.build(), CheckTab._row(), AppStore.dueChecks()
  /// [이후] 없음(값만 돌려준다)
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

/// [클래스] 저장된 지도(질문과 그 결과 지식 구조, 만든 시각).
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
  /// [기능] 성적이 있고 F로 시작하지 않으며 NP가 아니면 true.
  /// [UI/UX] 로드맵의 이수 완료 표시와 졸업요건 이수 학점 계산에 반영된다.
  /// [이전] courseMetrics()(pipeline.dart), NodeContext.statusOf()
  /// [이후] 없음(값만 돌려준다)
  bool get passed =>
      grade.isNotEmpty && !grade.startsWith('F') && grade != 'NP';

  /// A+, B0, F 등. 수강 중이면 빈 문자열.
  final String grade;

  /// "2학년 1학기" 같은 자유 형식.
  final String term;
}

/// 앱 설정, 자기 점검, 저장된 지도, 이수 내역을 SQLite에 보관한다.
class AppStore {
  /// [기능] setting·concept_check·saved_map·course_record·quiz_item·quiz_attempt 테이블을 만들고,
  ///        옛 DB에 없는 열을 더하며, 문서 삭제 시 점검 출처를 비우는 트리거를 만든 뒤 출처를 채운다.
  /// [UI/UX] 앱을 업데이트해도 설정·학습 기록이 그대로 남고 새 기능이 바로 동작한다.
  /// [이전] main()
  /// [이후] db.execute(CREATE TABLE/TRIGGER), _addColumn(), _fillCheckSources()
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
  /// [기능] doc_id 없는 점검 키를 모아 저장된 지도 노드 중 이름이 같은 것의 출처 문서·쪽으로 채운다.
  /// [UI/UX] 예전에 표시한 개념도 점검 탭에서 자료별로 묶여 보이고 퀴즈 근거를 찾을 수 있다.
  /// [이전] AppStore() 생성자
  /// [이후] maps(), AppDb.compact(), db.execute(UPDATE concept_check)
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

  /// [기능] 테이블에 그 열이 없을 때만 ALTER TABLE로 열을 더한다.
  /// [UI/UX] 옛 버전 DB를 쓰던 사용자도 오류 없이 새 기능을 쓸 수 있다.
  /// [이전] AppStore() 생성자
  /// [이후] db.select(PRAGMA table_info), db.execute(ALTER TABLE)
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
  /// [기능] 설정의 ai_provider 값을 AiProvider로 바꿔 돌려주고, 없으면 anthropic.
  /// [UI/UX] 설정 화면의 '현재 사용 중' 표시와 질문할 때 쓸 AI 서비스를 정한다.
  /// [이전] AppShell._modelFor(), _SettingsPageState.build(), _AiSettingsPageState(_selected 초기화, build)
  /// [이후] _get()
  AiProvider get provider =>
      AiProvider.values.where((p) => p.name == _get(_provider)).firstOrNull ??
      AiProvider.anthropic;

  /// [기능] 고른 제공자 이름을 설정에 저장한다.
  /// [UI/UX] AI 설정에서 적용하면 이후 질문이 그 제공자로 처리된다.
  /// [이전] _AiSettingsPageState._apply()
  /// [이후] _set()
  set provider(AiProvider p) => _set(_provider, p.name);

  /// 제공자별 키. 제공자를 바꿔도 다른 쪽 키는 남는다.
  /// [기능] 그 제공자의 설정 키로 저장된 API 키를 돌려준다(없으면 null).
  /// [UI/UX] AI 설정 화면에서 제공자를 바꾸면 그 제공자의 저장된 키가 입력칸에 채워진다.
  /// [이전] _AiSettingsPageState(_key 초기화, _select(), build()), apiKey
  /// [이후] _get()
  String? keyFor(AiProvider p) => _get(p.settingKey);

  /// [기능] 그 제공자의 API 키를 저장하거나(null·빈 값이면) 지운다.
  /// [UI/UX] AI 설정에서 키를 저장·삭제하면 다음 질문부터 반영된다.
  /// [이전] _AiSettingsPageState._apply(), _AiSettingsPageState._clear(), apiKey 세터
  /// [이후] _set()
  void setKey(AiProvider p, String? key) => _set(p.settingKey, key);

  /// 지금 선택한 제공자의 키.
  /// [기능] 현재 제공자의 키를 돌려준다.
  /// [UI/UX] 키가 없으면 질문·퀴즈·비교 대신 키 설정 안내가 뜨고, 설정 메뉴에 키 상태가 보인다.
  /// [이전] AppShell._ask(), AppShell._quiz(), AppShell._compare(), _SettingsPageState.build() 등
  /// [이후] keyFor(), provider
  String? get apiKey => keyFor(provider);

  /// [기능] 현재 제공자의 키를 저장한다.
  /// [UI/UX] 없음(앱 화면에서는 setKey()를 쓴다)
  /// [이전] lib 안 호출처 없음, 테스트(test/app_shell_test.dart)에서 키를 넣을 때 쓴다
  /// [이후] setKey(), provider
  set apiKey(String? v) => setKey(provider, v);

  /// 제공자별로 고른 모델. 저장된 게 없으면 기본 모델.
  /// [기능] 그 제공자의 모델 설정 id로 AiModel을 찾아 돌려준다(없으면 기본 모델).
  /// [UI/UX] 설정 화면의 모델 이름 표시와 실제 질문에 쓸 모델을 정한다.
  /// [이전] AppShell._modelFor(), _SettingsPageState.build(), _AiSettingsPageState.build()
  /// [이후] _get(), AiProvider.modelById()
  AiModel modelFor(AiProvider p) => p.modelById(_get(p.modelSettingKey));

  /// [기능] 그 제공자에 고른 모델 id를 저장한다.
  /// [UI/UX] AI 설정에서 모델을 고르면 다음 질문부터 그 모델이 쓰인다.
  /// [이전] _AiSettingsPageState._pickModel()
  /// [이후] _set()
  void setModel(AiProvider p, AiModel m) => _set(p.modelSettingKey, m.id);

  /// 다른 서비스가 쓰는 설정 값(예: 기본 대학요람을 넣었는지).
  /// [기능] 주어진 키의 설정 값을 돌려준다.
  /// [UI/UX] 대학요람을 이미 넣었는지 기억해 중복으로 넣지 않게 한다.
  /// [이전] HandbookSeeder._seeded()
  /// [이후] _get()
  String? setting(String key) => _get(key);

  /// [기능] 주어진 키에 설정 값을 저장하거나 지운다.
  /// [UI/UX] 대학요람 넣은 기록을 다음 실행까지 남긴다.
  /// [이전] HandbookSeeder._save()
  /// [이후] _set()
  void setSetting(String key, String? value) => _set(key, value);

  /// [기능] setting 테이블에서 키의 값을 읽고, 없거나 빈 문자열이면 null을 돌려준다.
  /// [UI/UX] 없음(설정 읽기 공통 처리)
  /// [이전] provider, keyFor(), modelFor(), setting()
  /// [이후] db.select(setting)
  String? _get(String key) {
    final rows = _appDb.db.select('SELECT value FROM setting WHERE key = ?', [
      key,
    ]);
    if (rows.isEmpty) return null;
    final v = rows.first['value'] as String;
    return v.isEmpty ? null : v;
  }

  /// [기능] 값을 다듬어 비었으면 행을 지우고, 아니면 setting 테이블에 넣거나 덮어쓴다(upsert).
  /// [UI/UX] 없음(설정 저장 공통 처리)
  /// [이전] provider 세터, setKey(), setModel(), setSetting()
  /// [이후] db.execute(DELETE / INSERT ... ON CONFLICT)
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
  /// [기능] 개념 키로 concept_check의 state를 읽어 Understanding으로 돌려준다(없으면 null).
  /// [UI/UX] 지도 노드 시트의 알아요/모르겠어요 선택 상태와 지도 위 이해도 표시에 쓰인다.
  /// [이전] _NodeSheetState(_u 초기화), NodeContext.understanding(), AppShell._quizFromMap()
  /// [이후] AppDb.compact(), db.select(concept_check)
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
  /// [기능] state가 null이면 기록을 지우고, 아니면 알아요=상자 3·모르겠어요=상자 0으로 저장한다.
  /// [UI/UX] 개념에 알아요/모르겠어요를 누르면 점검 탭 목록과 복습 일정에 바로 반영된다.
  /// [이전] _NodeSheetState._mark(), AppShell.build()의 CheckTab 표시 변경 콜백
  /// [이후] AppDb.compact(), _writeCheck(), db.execute(DELETE FROM concept_check)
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

  /// [기능] 상자 번호로 다음 복습 시각을 계산해 concept_check에 upsert한다(근거는 새 값이 있을 때만 바꿈).
  /// [UI/UX] 점검 기록과 다음 복습 날짜가 저장돼 점검 탭에 보인다.
  /// [이전] setUnderstanding(), recordQuizResult()
  /// [이후] db.execute(INSERT ... ON CONFLICT DO UPDATE)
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
  /// [기능] 현재 기록을 찾아 정답 여부로 상자·이해도·복습 시각을 정해 저장하고 변화(ReviewChange)를 돌려준다.
  /// [UI/UX] 퀴즈를 풀면 결과 화면에 "모르겠어요 → 알아요" 같은 변화와 다음 복습일이 보인다.
  /// [이전] answerQuiz()
  /// [이후] AppDb.compact(), checks(), _writeCheck(), db.execute(UPDATE concept_check due_at)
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
  /// [기능] concept_check 전체를 최근 표시 순으로 읽어 CheckEntry 목록으로 돌려준다.
  /// [UI/UX] 점검 탭의 개념 목록이 되고, AI 질문 때 내가 아는/모르는 개념을 프롬프트에 반영한다.
  /// [이전] AppShell.build()(CheckTab), StructuredSearch.run(), recordQuizResult(), checkOf(), dueChecks()
  /// [이후] db.select(concept_check)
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
  /// [기능] 복습 시각이 된 기록만 골라 모르는 개념 우선·오래 밀린 순으로 정렬해 돌려준다.
  /// [UI/UX] 하단 점검 탭에 복습할 개념 수 배지가 보인다.
  /// [이전] AppShell.build()
  /// [이후] checks(), CheckEntry.isDue()
  List<CheckEntry> dueChecks([DateTime? now]) {
    final t = now ?? DateTime.now();
    return checks().where((c) => c.isDue(t)).toList()..sort((a, b) {
      if (a.state != b.state) return a.state == Understanding.unknown ? -1 : 1;
      return a.dueAt.compareTo(b.dueAt);
    });
  }

  // ---- 퀴즈 ----

  /// [기능] 검증된 퀴즈 문제를 quiz_item에 저장하고 새 id를 돌려준다.
  /// [UI/UX] 한 번 만든 문제를 다음에 다시 써서 퀴즈가 빨리 뜨고 AI 비용이 줄어든다.
  /// [이전] QuizMaker._make()
  /// [이후] AppDb.compact(), db.execute(INSERT INTO quiz_item)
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
  /// [기능] 개념 이름들을 키로 바꿔 quiz_item을 조회하고 QuizQuestion 목록으로 돌려준다.
  /// [UI/UX] 이미 만든 문제가 있는 개념은 AI를 다시 부르지 않고 바로 퀴즈에 나온다.
  /// [이전] QuizMaker.prepare(), QuizMaker._pick()
  /// [이후] AppDb.compact(), db.select(quiz_item)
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
  /// [기능] quiz_item에서 그 문제를 지운다.
  /// [UI/UX] 신고한 이상한 문제가 다음 퀴즈에 다시 나오지 않는다.
  /// [이전] _QuizPageState._report()
  /// [이후] db.execute(DELETE FROM quiz_item)
  void deleteQuizItem(int id) =>
      _appDb.db.execute('DELETE FROM quiz_item WHERE id = ?', [id]);

  /// 점검 기록 하나를 [prev] 상태로 되돌린다. [prev]가 null이면 지운다.
  /// 신고한 퀴즈 문제의 답을 없던 일로 만들 때 쓴다.
  /// [기능] prev가 null이면 기록을 지우고, 아니면 prev의 모든 값으로 concept_check 행을 덮어쓴다.
  /// [UI/UX] 이상한 문제를 신고하면 그 문제로 바뀐 이해도·복습 일정이 원래대로 돌아간다.
  /// [이전] _QuizPageState._report()
  /// [이후] AppDb.compact(), db.execute(DELETE / INSERT OR REPLACE concept_check)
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
  /// [기능] 개념 키가 같은 점검 기록을 찾아 돌려준다(없으면 null).
  /// [UI/UX] 퀴즈 답을 확인하기 전 상태를 기억해 신고 시 되돌릴 수 있게 한다.
  /// [이전] _QuizPageState._check()
  /// [이후] AppDb.compact(), checks()
  CheckEntry? checkOf(String label) {
    final key = AppDb.compact(label);
    return checks().where((c) => c.key == key).firstOrNull;
  }

  /// 퀴즈 답 하나를 기록하고 이해도·복습 일정을 바꾼다.
  /// [기능] quiz_attempt에 풀이 기록을 넣고 recordQuizResult()로 점검 기록을 갱신해 변화를 돌려준다.
  /// [UI/UX] 퀴즈에서 답을 확인하면 정답 여부와 이해도 변화·다음 복습일이 바로 보인다.
  /// [이전] _QuizPageState._check()
  /// [이후] AppDb.compact(), db.execute(INSERT INTO quiz_attempt), recordQuizResult()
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
  /// [기능] 같은 질문의 기존 지도를 지우고 지식 구조 JSON을 saved_map에 저장해 id를 돌려준다.
  /// [UI/UX] AI 답이 끝나면 지도 탭의 저장된 지도·최근 지도 목록에 나타난다.
  /// [이전] AppShell._pushResult()의 onDone 콜백
  /// [이후] _sameQuestion(), deleteMap(), db.execute(INSERT INTO saved_map)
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
  /// [기능] 질문·자료 표시가 같은 저장된 지도를 찾아 돌려준다(없으면 null).
  /// [UI/UX] 같은 질문을 다시 하면 AI를 기다리지 않고 저장된 결과가 바로 뜬다.
  /// [이전] AppShell._ask()
  /// [이후] _sameQuestion(), maps()
  SavedMap? findMap(String question, String docsKey) {
    final ids = _sameQuestion(question, docsKey: docsKey).toSet();
    return maps().where((m) => ids.contains(m.id)).firstOrNull;
  }

  /// [기능] saved_map에서 질문(compact 비교)과 docsKey(주어졌을 때)가 같은 행의 id를 하나씩 내보낸다.
  /// [UI/UX] 띄어쓰기만 다른 같은 질문도 같은 지도로 취급되게 한다.
  /// [이전] saveMap(), findMap()
  /// [이후] AppDb.compact(), db.select(saved_map)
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
  /// [기능] "id:쪽수" 문자열들을 정렬해 쉼표로 이은 표시를 돌려준다.
  /// [UI/UX] 자료가 바뀌면 저장된 지도를 재사용하지 않고 새로 만들어 최신 내용을 반영한다.
  /// [이전] AppShell._docsKeyOf()
  /// [이후] 없음(값만 돌려준다)
  static String docsKeyOf(Iterable<({int id, int pages})> docs) {
    final parts = [for (final d in docs) '${d.id}:${d.pages}']..sort();
    return parts.join(',');
  }

  /// 최근 것부터. 읽을 수 없는 행(형식 변경 등)은 건너뛴다.
  /// [기능] saved_map을 최근 순(limit 있으면 그만큼)으로 읽어 JSON을 KnowledgeStructure로 풀어 돌려준다.
  /// [UI/UX] 지도 탭의 저장된 지도 목록과 질문 탭의 최근 지도 3개가 된다.
  /// [이전] AppShell.build(), findMap(), _fillCheckSources()
  /// [이후] db.select(saved_map), KnowledgeStructure.fromJson()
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

  /// [기능] saved_map에서 그 지도를 지운다.
  /// [UI/UX] 저장된 지도를 삭제하면 지도 목록에서 사라진다.
  /// [이전] AppShell._confirmDeleteMap(), saveMap()
  /// [이후] db.execute(DELETE FROM saved_map)
  void deleteMap(int id) =>
      _appDb.db.execute('DELETE FROM saved_map WHERE id = ?', [id]);

  // ---- 이수 내역 ----

  /// [기능] course_record를 추가 순으로 읽어 CourseRecord 목록으로 돌려준다.
  /// [UI/UX] 이수 내역 화면 목록, 설정의 과목 수, 로드맵 이수 표시·수강 계획에 쓰인다.
  /// [이전] _CoursesPageState.build(), StructuredSearch.run(), PlanView.build(), NodeContext.statusOf() 등
  /// [이후] db.select(course_record)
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

  /// [기능] 과목명이 비어 있지 않으면 성적(대문자)·학기·학점·이수구분과 함께 course_record에 넣는다.
  /// [UI/UX] 이수 내역 화면에서 과목을 추가하면 목록에 바로 나타난다.
  /// [이전] _CoursesPageState._add()
  /// [이후] db.execute(INSERT INTO course_record)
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

  /// [기능] course_record에서 그 과목을 지운다.
  /// [UI/UX] 이수 내역 화면에서 과목을 삭제하면 목록에서 사라진다.
  /// [이전] _CoursesPageState.build()의 삭제 버튼(onPressed)
  /// [이후] db.execute(DELETE FROM course_record)
  void removeCourse(int id) =>
      _appDb.db.execute('DELETE FROM course_record WHERE id = ?', [id]);
}
