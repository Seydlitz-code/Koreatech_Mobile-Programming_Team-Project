import '../db.dart';
import '../indexer.dart';

/// 인용문이 실제 원문 쪽에 있는지 확인한다(띄어쓰기·대소문자 무시).
/// 구조화 결과와 퀴즈가 함께 쓴다. 쪽 본문은 한 번 읽으면 기억한다.
class QuoteVerifier {
  QuoteVerifier(this.appDb);

  final AppDb appDb;
  final _pages = <(int, int), String>{};

  /// [quote]가 있는 (문서, 쪽). [own]을 먼저 보고, 없으면 [candidates]에서 찾는다.
  /// 어디에도 없으면 null.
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
  String pageCompact(int docId, int pageNo) => _pages.putIfAbsent((
    docId,
    pageNo,
  ), () => AppDb.compact(pageText(docId, pageNo)));

  /// 한 쪽의 원문(청크 겹침 제거).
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
