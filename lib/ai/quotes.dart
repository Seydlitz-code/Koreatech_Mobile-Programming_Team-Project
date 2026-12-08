// [파일] lib/ai/quotes.dart
// [역할] AI가 내놓은 인용문이 실제 PDF 원문 쪽에 있는지 DB의 청크를 이어 붙여 확인한다.
//        지식 구조 결과의 "근거 확인"과 퀴즈 문제 검증이 함께 쓴다.
import '../db.dart';
import '../indexer.dart';

/// 인용문이 실제 원문 쪽에 있는지 확인한다(띄어쓰기·대소문자 무시).
/// 구조화 결과와 퀴즈가 함께 쓴다. 쪽 본문은 한 번 읽으면 기억한다.
class QuoteVerifier {
  /// [기능] 원문을 읽을 AppDb를 받아 검증기를 만든다.
  QuoteVerifier(this.appDb);

  /// [기능] 청크를 읽어 올 앱 DB.
  final AppDb appDb;

  /// [기능] (문서 id, 쪽) → compact 쪽 본문 캐시.
  final _pages = <(int, int), String>{};

  /// [quote]가 있는 (문서, 쪽). [own]을 먼저 보고, 없으면 [candidates]에서 찾는다.
  /// 어디에도 없으면 null.
  /// [기능] 인용문을 compact로 바꿔 지정 쪽→후보 쪽 순으로 포함 여부를 보고, 찾은 (문서, 쪽)을 돌려준다.
  /// [UI/UX] 노드·퀴즈 문제에 "근거 확인됨" 표시와 올바른 출처 쪽이 붙게 해, 누르면 맞는 쪽으로 간다.
  /// [이전] StructuredSearch.verifyQuotes(), QuizMaker.validate()
  /// [이후] AppDb.compact(), pageCompact()
  (int, int)? locate(
    String quote, {
    (int, int)? own,
    Iterable<(int, int)> candidates = const [],
  }) {
    final q = AppDb.compact(quote);
    if (q.isEmpty) return null;
    if (own != null && pageCompact(own.$1, own.$2).contains(q)) return own;
    for (final c in candidates) {
      if (c != own && pageCompact(c.$1, c.$2).contains(q)) return c;
    }
    return null;
  }

  /// 한 쪽의 청크를 겹침을 빼고 이어 붙인 compact 문자열.
  /// 인용이 청크 경계에 걸쳐 있어도 찾을 수 있다.
  /// [기능] (문서, 쪽)의 원문을 compact 문자열로 만들어 캐시에 두고 돌려준다(두 번째부터는 캐시).
  /// [UI/UX] 같은 쪽을 여러 번 검사해도 DB를 다시 읽지 않아 결과가 빨리 뜬다.
  /// [이전] locate()
  /// [이후] pageText(), AppDb.compact()
  String pageCompact(int docId, int pageNo) => _pages.putIfAbsent((
    docId,
    pageNo,
  ), () => AppDb.compact(pageText(docId, pageNo)));

  /// 한 쪽의 원문(청크 겹침 제거).
  /// [기능] chunk 테이블에서 한 쪽의 청크를 순서대로 읽고, 앞 청크와 겹친 부분을 떼어 이어 붙인다.
  /// [UI/UX] 퀴즈 문제를 만들 때 AI에게 쪽 전체 원문을 넘겨, 원문에 근거한 문제가 나오게 한다.
  /// [이전] pageCompact(), QuizMaker._make()
  /// [이후] appDb.db.select(SELECT text FROM chunk ...)
  String pageText(int docId, int pageNo) {
    final rows = appDb.db.select(
      'SELECT text FROM chunk WHERE doc_id = ? AND page_no = ? ORDER BY id',
      [docId, pageNo],
    );
    final buf = StringBuffer();
    String? prev;
    for (final r in rows) {
      var t = r['text'] as String;
      const o = PdfIndexer.chunkOverlap;
      if (prev != null && prev.length > o) {
        final tail = prev.substring(prev.length - o);
        if (t.startsWith(tail)) t = t.substring(o);
      }
      buf.write(t);
      prev = r['text'] as String;
    }
    return buf.toString();
  }
}
