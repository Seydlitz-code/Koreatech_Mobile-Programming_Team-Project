import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:pdf_search_app/db.dart';
import 'package:pdf_search_app/indexer.dart';
import 'package:pdfrx/pdfrx.dart';

/// PDF를 열지 않고 문서 행만 만드는 색인기. 파일 내용이 무엇이든 받는다.
class FakeIndexer extends PdfIndexer {
  FakeIndexer(this.appDb) : super(appDb);

  final AppDb appDb;

  /// 문서마다 있다고 치는 쪽수.
  int pages = 3;

  /// null이 아니면 이만큼만 색인하고 실패한다(앱이 꺼진 상황).
  int? failAfter;

  /// register가 불린 경로.
  final registered = <String>[];

  @override
  Future<int> register(
    String path, {
    String? title,
    int? folderId,
    ProgressCallback? onProgress,
    PdfPasswordProvider? passwordProvider,
  }) async {
    registered.add(path);
    final hash = (await sha1.bind(File(path).openRead()).first).toString();
    final id = upsertDocument(path, hash, title: title, folderId: folderId);
    final stop = failAfter;
    final done = stop ?? pages;
    appDb.db.execute(
      'UPDATE document SET page_count = ?, indexed_pages = ? WHERE id = ?',
      [pages, done, id],
    );
    onProgress?.call(done, pages);
    if (stop != null) throw StateError('중단');
    return id;
  }
}
