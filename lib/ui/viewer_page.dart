// [파일] lib/ui/viewer_page.dart
// [역할] PDF 뷰어 화면. 문서를 지정한 쪽부터 열고, 검색어·근거 문구를 페이지 위에 강조하며,
//        암호 걸린 PDF는 암호를 물어 연다.
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../library.dart';
import '../search.dart';
import 'common.dart';

/// PDF를 [initialPage]부터 보여 주고, [terms]가 있으면 페이지 위에 강조한다.
class ViewerPage extends StatefulWidget {
  const ViewerPage({
    super.key,
    required this.doc,
    this.initialPage = 1,
    this.terms = const [],
  });

  final PdfDoc doc;
  final int initialPage;

  /// 공백 제거된 소문자 검색 토큰.
  final List<String> terms;

  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

/// [클래스] ViewerPage의 상태. PDF 뷰어 컨트롤러, 본문 검색기, 지금 보는 쪽 번호를 들고 있다.
class _ViewerPageState extends State<ViewerPage> {
  /// [기능] pdfrx 뷰어를 조작하는 컨트롤러.
  final _controller = PdfViewerController();

  /// [기능] 페이지 글자에서 검색어를 찾아 강조하는 검색기. 결과가 바뀌면 _onSearch를 부른다.
  late final _searcher = PdfTextSearcher(_controller)..addListener(_onSearch);

  /// [기능] 지금 보고 있는 쪽 번호(앱바에 표시).
  late int _page = widget.initialPage;

  /// [기능] 화면을 닫을 때 검색기 리스너를 떼고 검색기를 정리한다.
  /// [UI/UX] 없음
  /// [이전] Flutter 프레임워크(위젯이 화면에서 사라질 때)
  /// [이후] 없음
  @override
  void dispose() {
    _searcher
      ..removeListener(_onSearch)
      ..dispose();
    super.dispose();
  }

  /// [기능] 검색기 결과가 바뀌면 화면을 다시 그린다.
  /// [UI/UX] 검색어 강조 표시가 찾는 대로 페이지 위에 나타난다.
  /// [이전] PdfTextSearcher 리스너(_searcher 결과가 바뀔 때)
  /// [이후] 없음(setState만 한다)
  void _onSearch() {
    if (mounted) setState(() {});
  }

  /// pdfrx가 암호를 요구할 때마다 부른다(틀리면 다시 부른다). null이면 열지 않는다.
  var _tries = 0;

  /// [기능] 암호 입력 대화상자를 띄워 사용자가 넣은 암호를 돌려준다(두 번째부터는 '다시 입력' 표시).
  /// [UI/UX] 암호 걸린 PDF를 열면 암호 입력 창이 뜬다.
  /// [이전] pdfrx PdfViewer.file의 passwordProvider(문서를 열 때)
  /// [이후] askPdfPassword()
  Future<String?> _passwordProvider() async {
    if (!mounted) return null;
    return askPdfPassword(context, widget.doc.title, retry: _tries++ > 0);
  }

  /// [기능] 앱바(제목·쪽 표시)와 PDF 뷰어를 그리고, 뷰어가 준비되면 검색어로 본문 검색을 시작한다.
  /// [UI/UX] 지정한 쪽부터 PDF가 열리고 검색어가 강조되며, 넘길 때마다 "n / 전체쪽"이 바뀐다.
  ///      파일이 없으면 'PDF를 열 수 없습니다' 안내가 보인다.
  /// [이전] Flutter 프레임워크(_AppShellState._open()의 Navigator.push로 생성 시)
  /// [이후] PdfViewer.file, SearchEngine.spacingTolerantPattern(), PdfTextSearcher.startTextSearch(),
  ///      _passwordProvider()
  @override
  Widget build(BuildContext context) {
    final total = widget.doc.pageCount;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.doc.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Text(total > 0 ? '$_page / $total쪽' : '$_page쪽'),
            ),
          ),
        ],
      ),
      body: PdfViewer.file(
        widget.doc.filePath,
        controller: _controller,
        initialPageNumber: widget.initialPage,
        // 암호가 걸린 PDF는 열 때 암호를 묻는다. 취소하면 오류 안내가 뜬다.
        passwordProvider: _passwordProvider,
        params: PdfViewerParams(
          onViewerReady: (document, controller) {
            final pattern = SearchEngine.spacingTolerantPattern(widget.terms);
            if (pattern != null) {
              _searcher.startTextSearch(
                pattern,
                goToFirstMatch: false,
                searchImmediately: true,
                startPageNumber: widget.initialPage,
              );
            }
          },
          onPageChanged: (page) {
            if (page != null && mounted) setState(() => _page = page);
          },
          pagePaintCallbacks: [_searcher.pageTextMatchPaintCallback],
          errorBannerBuilder: (context, error, stackTrace, documentRef) =>
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    'PDF를 열 수 없습니다.\n파일이 옮겨졌거나 지워졌을 수 있어요.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
        ),
      ),
    );
  }
}
