// [파일] lib/search.dart
// [역할] 자료함 PDF의 청크에서 검색어를 찾고(FTS5/LIKE) 점수를 매겨 (문서, 페이지)별 검색 결과를 돌려준다.
//        미리보기·하이라이트 구간·뷰어 강조용 정규식도 만든다. 검색 탭, AI 근거 찾기, 퀴즈가 쓴다.
import 'dart:math' as math;

import 'package:sqlite3/sqlite3.dart';

import 'db.dart';

/// [클래스] 검색 결과 한 건(청크·문서·페이지·미리보기·점수·하이라이트 토큰).
class SearchHit {
  SearchHit({
    required this.chunkId,
    required this.docId,
    required this.pageNo,
    required this.snippet,
    required this.score,
    required this.terms,
  });

  final int chunkId;
  final int docId;
  final int pageNo; // 1부터 시작
  final String snippet; // 결과 리스트 미리보기
  final double score;
  final List<String> terms; // 하이라이트에 쓸 검색어 토큰
}

/// [클래스] 단어 검색 엔진. DB에서 후보 청크를 모으고 Dart 점수로 순위를 매긴다.
class SearchEngine {
  SearchEngine(this._appDb);
  final AppDb _appDb;

  /// 자연어 검색. 어순/띄어쓰기가 달라도 찾는다.
  /// 결과는 (문서, 페이지)당 최고 점수 청크 하나만 반환한다.
  ///
  /// [docId]를 주면 그 문서에서만, [docIds]를 주면 그 문서들에서만,
  /// [folderId]를 주면 그 폴더의 문서에서만 찾는다. [docIds]가 비어 있으면 찾을 곳이 없다.
  /// 모두 SQL에서 거르므로 [limit]은 걸러진 결과에 적용된다.
  /// [기능] 검색어를 토큰으로 나눠 compact·조사 제거 후 후보 청크를 모으고, 점수를 매겨
  ///        (문서, 페이지)당 최고점만 남긴 뒤 점수 순 상위 limit개를 돌려준다.
  /// [UI/UX] 검색 탭에 띄어쓰기·어순이 달라도 관련 페이지가 점수 순 결과 카드로 뜨게 한다.
  /// [이전] _SearchTabState._search(), StructuredSearch.retrieve(), QuizMaker._pick(), QuizMaker._make()
  /// [이후] AppDb.compact(), stem(), _candidates(), scoreCompact(), makeSnippet()
  List<SearchHit> search(
    String query, {
    int? docId,
    Iterable<int>? docIds,
    int? folderId,
    int limit = 30,
  }) {
    final ids = docIds?.toSet().toList();
    if (ids != null && ids.isEmpty) return const [];
    final rawTokens = query
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (rawTokens.isEmpty) return const [];

    // 검색용(공백 제거/소문자) 토큰, 중복 제거
    final tokens = rawTokens.map(AppDb.compact).toSet().toList();

    // 1) 후보 수집: 토큰(조사를 뗀 형태) 중 하나라도 포함한 청크
    final candidates = _candidates(
      tokens.map(stem).toSet().toList(),
      docId,
      ids,
      folderId,
    );

    // 하이라이트·미리보기는 조사를 뗀 형태로 찾는다("선수과목은" → "선수과목").
    final terms = tokens.map(stem).toSet().toList();

    // 2) 점수 계산 + (문서, 페이지)당 최고점만 유지
    final best = <String, SearchHit>{};
    for (final r in candidates.values) {
      final score = scoreCompact(tokens, r['compact'] as String);
      if (score <= 0) continue;
      final hit = SearchHit(
        chunkId: r['id'] as int,
        docId: r['doc_id'] as int,
        pageNo: r['page_no'] as int,
        snippet: makeSnippet(r['text'] as String, terms),
        score: score,
        terms: terms,
      );
      final key = '${hit.docId}:${hit.pageNo}';
      if (best[key] == null || best[key]!.score < hit.score) best[key] = hit;
    }

    final results = best.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return results.take(limit).toList();
  }

  /// 3글자 이상은 FTS5 색인으로, 그보다 짧으면 LIKE로 찾아 합친다.
  /// [기능] 휴지통 제외·문서/폴더 범위 조건을 붙여 FTS5(MATCH) 또는 LIKE로 후보 청크 행을 모아
  ///        청크 id → 행 맵으로 돌려준다. FTS 오류 시 LIKE로 대신한다.
  /// [UI/UX] 자료가 많아도 검색이 빠르고, 고른 범위(문서·폴더) 안에서만 결과가 나온다.
  /// [이전] search()
  /// [이후] ftsQuery(), db.select(chunk_fts MATCH / chunk LIKE)
  Map<int, Map<String, Object?>> _candidates(
    List<String> stems,
    int? docId,
    List<int>? docIds,
    int? folderId,
  ) {
    // 문서·폴더 조건. 두 조회 모두 chunk를 c로 부른다. 휴지통 문서는 항상 뺀다.
    final scope =
        ' AND c.doc_id IN (SELECT id FROM document WHERE deleted_at IS NULL)'
        '${docId != null ? ' AND c.doc_id = ?' : ''}'
        '${docIds != null ? ' AND c.doc_id IN (${List.filled(docIds.length, '?').join(', ')})' : ''}'
        '${folderId != null ? ' AND c.doc_id IN (SELECT id FROM document WHERE folder_id = ?)' : ''}';
    final scopeArgs = [?docId, ...?docIds, ?folderId];
    final out = <int, Map<String, Object?>>{};

    /// [기능] 조회한 행들을 청크 id 기준으로 out 맵에 넣어 중복을 합친다.
    void addRows(Iterable<Row> rows) {
      for (final r in rows) {
        out[r['id'] as int] = Map<String, Object?>.from(r);
      }
    }

    final long = [
      for (final t in stems)
        if (t.runes.length >= 3) t,
    ];
    final short = [
      for (final t in stems)
        if (t.runes.length < 3) t,
    ];
    if (long.isNotEmpty && _appDb.ftsAvailable) {
      try {
        addRows(
          _appDb.db.select(
            'SELECT c.id, c.doc_id, c.page_no, c.text, c.compact '
            'FROM chunk_fts JOIN chunk c ON c.id = chunk_fts.rowid '
            'WHERE chunk_fts MATCH ?$scope '
            'ORDER BY bm25(chunk_fts) LIMIT $ftsLimit',
            [ftsQuery(long), ...scopeArgs],
          ),
        );
      } on SqliteException {
        short.addAll(long); // 색인이 망가졌으면 LIKE로 찾는다.
      }
    } else {
      short.addAll(long);
    }
    for (final t in short) {
      final escaped = t
          .replaceAll(r'\', r'\\')
          .replaceAll('%', r'\%')
          .replaceAll('_', r'\_');
      addRows(
        _appDb.db.select(
          'SELECT c.id, c.doc_id, c.page_no, c.text, c.compact FROM chunk c '
          "WHERE c.compact LIKE ? ESCAPE '\\'$scope",
          ['%$escaped%', ...scopeArgs],
        ),
      );
    }
    return out;
  }

  /// FTS 후보 상한. 최종 순위는 Dart 점수로 다시 매긴다.
  static const ftsLimit = 500;

  /// FTS5 MATCH 식. 토큰마다 큰따옴표로 감싸 AND, NEAR, *, - 같은 문법을 글자로 다룬다.
  /// [기능] 빈 토큰을 빼고 각 토큰을 따옴표로 감싸 OR로 이은 MATCH 문자열을 돌려준다.
  /// [UI/UX] 검색어에 특수 기호가 있어도 오류 없이 검색되게 한다.
  /// [이전] _candidates()
  /// [이후] 없음(값만 돌려준다)
  static String ftsQuery(List<String> tokens) => tokens
      .where((t) => t.isNotEmpty)
      .map((t) => '"${t.replaceAll('"', '""')}"')
      .join(' OR ');

  /// 순수 함수: 청크 하나의 점수. (tokens: 공백 제거된 소문자 토큰)
  ///
  ///  - 포함된 토큰 비율            : 0 ~ 1
  ///  - 모든 토큰이 가까울수록 가산 : 0 ~ 1
  ///  - 토큰 순서만 바꾼 연속 문자열과 일치("공학융합계열") : +2
  ///  - 일치한 토큰이 여러 번 나올수록 가산 : 0 ~ 0.5 미만
  ///    (한 단어 검색이 모두 같은 점수가 되던 문제를 막는다)
  ///
  /// 토큰이 그대로 없으면 끝의 조사를 뗀 형태로 다시 찾는다("선수과목은").
  /// [기능] 토큰 일치 비율·출현 빈도·근접도·순서 무관 연속 일치를 더해 청크 점수를 돌려준다.
  /// [UI/UX] 검색어와 가장 잘 맞는 페이지가 결과 목록 맨 위에 오게 한다.
  /// [이전] search()
  /// [이후] stem(), _permutations()
  static double scoreCompact(List<String> tokens, String compactText) {
    final n = tokens.length;
    final spans = <List<int>>[]; // [start, end)
    final forms = <String>[]; // 실제로 일치한 형태
    for (final t in tokens) {
      var form = t;
      var i = compactText.indexOf(t);
      if (i < 0) {
        form = stem(t);
        i = form == t ? -1 : compactText.indexOf(form);
      }
      if (i >= 0) {
        spans.add([i, i + form.length]);
        forms.add(form);
      }
    }
    final matched = spans.length;
    if (matched == 0) return 0;
    if (n >= 2 && matched < 2) return 0; // 다중 토큰은 최소 2개 일치

    var score = matched / n;

    // 출현 빈도: 한 번이면 0, 많을수록 0.5에 가까워진다.
    var occurrences = 0;
    for (final f in forms) {
      for (
        var i = compactText.indexOf(f);
        i >= 0;
        i = compactText.indexOf(f, i + f.length)
      ) {
        occurrences++;
      }
    }
    score += 0.5 * (1 - matched / occurrences);

    if (matched == n) {
      final minStart = spans.map((s) => s[0]).reduce(math.min);
      final maxEnd = spans.map((s) => s[1]).reduce(math.max);
      final tokenLen = forms.fold<int>(0, (a, t) => a + t.length);
      final gap = math.max(0, (maxEnd - minStart) - tokenLen);
      score += 1 / (1 + gap / 10);

      // 순서 무관 "붙어 있음" 검사 (토큰 5개 이하만: 5! = 120)
      if (n >= 2 && n <= 5) {
        for (final perm in _permutations(forms)) {
          if (compactText.contains(perm.join())) {
            score += 2;
            break;
          }
        }
      }
    }
    return score;
  }

  /// 검색어 끝에 붙은 조사를 뗀다. 남는 글자가 2자 미만이면 그대로 둔다.
  /// 원문에 그대로 있는 토큰은 먼저 그대로 찾으므로 "경로" 같은 말은 손해가 없다.
  /// [기능] _particles 목록(긴 것부터)과 끝이 맞으면 조사를 뗀 토큰을, 아니면 그대로 돌려준다.
  /// [UI/UX] "선수과목은"처럼 조사를 붙여 검색해도 "선수과목"이 있는 페이지가 찾아진다.
  /// [이전] search(), scoreCompact(), QuizMaker._sameWord()
  /// [이후] 없음(값만 돌려준다)
  static String stem(String token) {
    for (final p in _particles) {
      if (token.length - p.length >= 2 && token.endsWith(p)) {
        return token.substring(0, token.length - p.length);
      }
    }
    return token;
  }

  // 긴 것부터 검사한다.
  static const _particles = [
    '에서는',
    '으로는',
    '이란',
    '에서',
    '으로',
    '까지',
    '부터',
    '에는',
    '이랑',
    '은',
    '는',
    '이',
    '가',
    '을',
    '를',
    '의',
    '에',
    '와',
    '과',
    '로',
    '란',
    '도',
  ];

  /// 원문에서 첫 매칭 위치 주변을 잘라 미리보기로 만든다.
  /// (tokens: 공백 제거된 소문자 토큰)
  /// [기능] compact 위치를 원문 위치로 되돌려 첫 일치 앞 30자·뒤 90자를 잘라 말줄임표를 붙인다.
  /// [UI/UX] 검색 결과 카드에 검색어가 들어 있는 부분이 미리보기로 보인다.
  /// [이전] search()
  /// [이후] compactWithOrigin()
  static String makeSnippet(
    String text,
    List<String> tokens, {
    int before = 30,
    int after = 90,
  }) {
    final (:compact, :origin) = compactWithOrigin(text);
    var pos = -1;
    for (final t in tokens) {
      final i = compact.indexOf(t);
      if (i >= 0 && (pos < 0 || origin[i] < pos)) pos = origin[i];
    }
    if (pos < 0) pos = 0; // 못 찾으면 청크 앞부분
    final s = math.max(0, pos - before);
    final e = math.min(text.length, pos + after);
    return '${s > 0 ? '…' : ''}${text.substring(s, e)}${e < text.length ? '…' : ''}';
  }

  /// [text]에서 [terms](공백 제거된 소문자 토큰)가 나타나는 원문 구간을
  /// 겹치지 않게 합쳐 시작 순으로 돌려준다. 끝은 포함하지 않는다.
  /// 원문에 띄어쓰기가 끼어 있어도 찾는다("융합 계열" ← "융합계열").
  /// [기능] 모든 일치 위치를 원문 구간으로 바꾸고 정렬·병합해 (시작, 끝) 목록을 돌려준다.
  /// [UI/UX] 검색 결과 미리보기와 퀴즈 근거 문장에서 검색어 부분이 강조 표시된다.
  /// [이전] _SearchTabState._buildResults(), QuizMaker.validate()
  /// [이후] compactWithOrigin()
  static List<(int start, int end)> matchRanges(
    String text,
    List<String> terms,
  ) {
    final (:compact, :origin) = compactWithOrigin(text);
    final ranges = <(int, int)>[];
    for (final t in terms) {
      if (t.isEmpty) continue;
      var i = compact.indexOf(t);
      while (i >= 0) {
        ranges.add((origin[i], origin[i + t.length - 1] + 1));
        i = compact.indexOf(t, i + 1);
      }
    }
    ranges.sort((a, b) => a.$1.compareTo(b.$1));

    final merged = <(int, int)>[];
    for (final r in ranges) {
      if (merged.isNotEmpty && r.$1 <= merged.last.$2) {
        final last = merged.removeLast();
        merged.add((last.$1, math.max(last.$2, r.$2)));
      } else {
        merged.add(r);
      }
    }
    return merged;
  }

  /// 토큰 글자 사이에 공백·줄바꿈이 끼어 있어도 맞는 정규식(대소문자 무시).
  /// PDF 뷰어에서 페이지 위 강조에 쓴다. 예: "융합계열" → 융\s*합\s*계\s*열
  /// [기능] 토큰 글자 사이에 \s*를 끼운 정규식들을 |로 묶어 돌려준다. 토큰이 없으면 null.
  /// [UI/UX] PDF 뷰어 페이지 위에서 줄이 바뀌거나 띄어 쓴 검색어도 강조 표시된다.
  /// [이전] _ViewerPageState.build()
  /// [이후] 없음(값만 돌려준다)
  static RegExp? spacingTolerantPattern(List<String> terms) {
    final parts = [
      for (final t in terms)
        if (t.isNotEmpty) t.split('').map(RegExp.escape).join(r'\s*'),
    ];
    if (parts.isEmpty) return null;
    return RegExp(parts.join('|'), caseSensitive: false);
  }

  static final _whitespace = RegExp(r'\s');

  /// [AppDb.compact]와 같은 문자열(공백 제거 + 소문자)을 만들면서,
  /// 그 문자열의 각 글자가 원문 [text]의 몇 번째 글자에서 왔는지도 함께 돌려준다.
  /// compact 기준으로 찾은 위치를 원문 위치로 되돌릴 때 쓴다
  /// (하이라이트에도 같은 표를 쓰면 된다).
  /// [기능] 공백을 건너뛰고 글자마다 소문자로 바꾸며 원문 인덱스 표(origin)를 함께 만든다.
  /// [UI/UX] 미리보기·강조 위치가 원문과 어긋나지 않게 한다.
  /// [이전] makeSnippet(), matchRanges()
  /// [이후] 없음(값만 돌려준다)
  static ({String compact, List<int> origin}) compactWithOrigin(String text) {
    final buf = StringBuffer();
    final origin = <int>[];
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (_whitespace.hasMatch(ch)) continue;
      // 'İ'처럼 소문자로 바꾸면 길이가 늘어나는 글자가 있으므로 글자마다 바꾼다.
      final lower = ch.toLowerCase();
      buf.write(lower);
      for (var k = 0; k < lower.length; k++) {
        origin.add(i);
      }
    }
    return (compact: buf.toString(), origin: origin);
  }

  /// [기능] 목록의 모든 순열을 재귀로 하나씩 만들어 낸다(sync*).
  /// [UI/UX] "융합계열 공학"처럼 순서를 바꿔 쓴 검색어도 붙어 있는 원문을 높은 순위로 올린다.
  /// [이전] scoreCompact()
  /// [이후] _permutations()(재귀)
  static Iterable<List<String>> _permutations(List<String> items) sync* {
    if (items.length <= 1) {
      yield List.of(items);
      return;
    }
    for (var i = 0; i < items.length; i++) {
      final rest = [...items.sublist(0, i), ...items.sublist(i + 1)];
      for (final p in _permutations(rest)) {
        yield [items[i], ...p];
      }
    }
  }
}
