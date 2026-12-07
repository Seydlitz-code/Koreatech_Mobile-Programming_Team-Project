import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_search_app/db.dart';
import 'package:pdf_search_app/library.dart';
import 'package:pdf_search_app/ui/scope_picker.dart';

void main() {
  PdfDoc doc(int id, int folderId) => PdfDoc(
    id: id,
    title: '문서 $id',
    filePath: '/x/$id.pdf',
    pageCount: 1,
    indexedPages: 1,
    folderId: folderId,
  );

  const handbook = DocFolder(id: 1, name: '대학요람', kind: FolderKind.handbook);
  const lecture = DocFolder(id: 2, name: '강의 자료', kind: FolderKind.lecture);
  final docs = [doc(10, 1), doc(11, 1), doc(20, 2)];

  test('아무것도 고르지 않으면 폴더의 모든 파일에서 찾는다', () {
    expect(SearchScope.all.docsIn(docs).map((d) => d.id), [10, 11, 20]);
    expect(const SearchScope(folderId: 1).docsIn(docs).map((d) => d.id), [
      10,
      11,
    ]);
  });

  test('폴더를 바꾸면 그 폴더에 있는 고른 파일만 남는다', () {
    final s = SearchScope.all.withDocs({10, 20});
    expect(s.withFolder(1, docs).docIds, {10});
    expect(s.withFolder(2, docs).docIds, {20});
    expect(s.withFolder(null, docs).docIds, {10, 20});
  });

  test('fitTo는 "모든 파일"을 그대로 두고, 지워진 폴더와 파일을 정리한다', () {
    expect(
      const SearchScope(folderId: 1).fitTo(docs, [handbook, lecture]),
      const SearchScope(folderId: 1),
    );
    final s = const SearchScope(folderId: 2, docIds: {20, 99});
    expect(s.fitTo(docs, [handbook, lecture]).docIds, {20});
    // 폴더가 지워지면 전체로 돌아가고 남은 파일은 유지한다.
    expect(s.fitTo(docs, [handbook]), SearchScope.all.withDocs({20}));
  });
}
