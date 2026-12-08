// [파일] lib/ui/search_tab.dart
// [역할] 검색 탭 화면. 입력한 검색어로 자료함 PDF에서 일치하는 페이지를 찾아(범위 선택 가능)
//        점수 순 결과 카드로 보여 주고, 누르면 그 쪽을 PDF 뷰어로 연다.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../db.dart';
import '../library.dart';
import '../search.dart';
import 'common.dart';
import 'highlighted_text.dart';
import 'scope_picker.dart';

/// 검색 탭: 검색어를 입력하면 일치하는 페이지를 점수 순으로 보여 준다.
class SearchTab extends StatefulWidget {
  const SearchTab({
    super.key,
    required this.docs,
    required this.folders,
    required this.engine,
    required this.onOpen,
  });

  final List<PdfDoc> docs;

  /// 자료함의 모든 폴더(범위 고르기 칩).
  final List<DocFolder> folders;
  final SearchEngine engine;
  final void Function(PdfDoc doc, int page, List<String> terms) onOpen;

  @override
  State<SearchTab> createState() => _SearchTabState();
}

/// [클래스] SearchTab의 상태. 검색어 입력, 입력 지연 타이머, 검색 결과, 검색 범위를 들고 있다.
class _SearchTabState extends State<SearchTab> {
  /// [기능] 검색어 입력 칸 컨트롤러.
  final _query = TextEditingController();

  /// [기능] 입력이 멈춘 뒤 검색하도록 기다리는 타이머.
  Timer? _debounce;

  /// [기능] 지금 보여 줄 검색 결과.
  List<SearchHit> _hits = const [];

  /// 찾을 폴더와 파일.
  SearchScope _scope = SearchScope.all;

  /// [기능] 문서·폴더 목록이 바뀌면 범위를 새 목록에 맞추고 검색 결과를 다시 계산한다.
  /// [UI/UX] PDF를 추가·삭제·이동해도 검색 결과와 범위 칩이 바로 맞게 바뀐다.
  /// [이전] Flutter 프레임워크(부모 AppShell이 다시 그려 새 위젯을 줄 때)
  /// [이후] SearchScope.fitTo(), _search()
  @override
  void didUpdateWidget(SearchTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 문서나 폴더가 추가·삭제·이동·색인되면 범위를 맞추고 결과도 다시 계산한다.
    if (!identical(oldWidget.docs, widget.docs) ||
        !identical(oldWidget.folders, widget.folders)) {
      _scope = _scope.fitTo(widget.docs, widget.folders);
      _hits = _search();
    }
  }

  /// [기능] 입력한 검색어와 지금 범위(폴더·파일)로 검색 엔진을 불러 결과 목록을 돌려준다. 빈 검색어면 빈 목록.
  /// [UI/UX] 고른 범위 안에서만 일치하는 페이지가 결과로 나온다.
  /// [이전] didUpdateWidget(), _setScope(), _runSearch()
  /// [이후] SearchEngine.search()
  List<SearchHit> _search() {
    final q = _query.text.trim();
    if (q.isEmpty) return const [];
    return widget.engine.search(
      q,
      folderId: _scope.folderId,
      docIds: _scope.docIds.isEmpty ? null : _scope.docIds,
    );
  }

  /// [기능] 새 검색 범위를 저장하고 그 범위로 다시 검색한다.
  /// [UI/UX] 범위 칩이나 파일 선택을 바꾸면 결과가 즉시 바뀐다.
  /// [이전] ScopePicker의 범위 변경 → onChanged 콜백
  /// [이후] _search()
  void _setScope(SearchScope scope) {
    setState(() {
      _scope = scope;
      _hits = _search();
    });
  }

  /// [기능] 화면이 사라질 때 대기 중인 검색 타이머를 취소하고 입력 컨트롤러를 정리한다.
  /// [UI/UX] 없음
  /// [이전] Flutter 프레임워크(위젯이 화면에서 사라질 때)
  /// [이후] 없음
  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  /// [기능] 글자가 바뀔 때마다 타이머를 다시 걸어 250ms 동안 입력이 없으면 검색하게 한다.
  /// [UI/UX] 타자를 칠 때마다 결과가 깜빡이지 않고 입력을 멈추면 결과가 뜬다. 지우기 버튼도 갱신된다.
  /// [이전] 사용자가 검색어를 입력할 때(TextField onChanged)
  /// [이후] _runSearch()(타이머 만료 후)
  void _onQueryChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _runSearch);
    setState(() {}); // 지우기 버튼 표시 갱신
  }

  /// [기능] 대기 타이머를 취소하고 바로 검색해 결과를 갱신한다.
  /// [UI/UX] 입력을 멈추거나, 검색 키·지우기 버튼을 누르면 결과 목록이 바뀐다.
  /// [이전] _onQueryChanged()의 타이머, TextField onSubmitted, 지우기 버튼 onPressed
  /// [이후] _search()
  void _runSearch() {
    _debounce?.cancel();
    setState(() => _hits = _search());
  }

  /// [기능] 머리글, 검색어 입력 칸(지우기 버튼), 범위 고르기, 결과 목록을 차례로 그린다.
  /// [UI/UX] 검색 탭 화면 전체. 문서가 있을 때만 범위 고르기가 보인다.
  /// [이전] Flutter 프레임워크(위젯 생성 시, setState 후 다시 그릴 때)
  /// [이후] ScopePicker, _onQueryChanged(), _runSearch(), _setScope(), _buildResults()
  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.sm,
        AppSpace.screen,
        AppSpace.section,
      ),
      children: [
        const PageHeader(title: '내용 검색', subtitle: '찾고 싶은 학사 정보를 입력하세요.'),
        TextField(
          controller: _query,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: '예: 졸업 이수 학점, 수강 신청',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _query.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '지우기',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _query.clear();
                      _runSearch();
                    },
                  ),
          ),
          onChanged: _onQueryChanged,
          onSubmitted: (_) => _runSearch(),
        ),
        if (widget.docs.isNotEmpty) ...[
          const SizedBox(height: AppSpace.md),
          ScopePicker(
            docs: widget.docs,
            folders: widget.folders,
            scope: _scope,
            onChanged: _setScope,
          ),
        ],
        const SizedBox(height: AppSpace.xl),
        ..._buildResults(),
      ],
    );
  }

  /// [기능] 상황에 따라 '문서 없음'/'결과 없음' 안내나 "검색 결과 n건" 제목과 결과 카드 목록을 만든다.
  /// [UI/UX] 결과 카드를 누르면 그 쪽이 PDF 뷰어로 열리고 검색어가 강조된다.
  /// [이전] build()
  /// [이후] SearchEngine.matchRanges(), SearchResultCard, onOpen(→ _AppShellState._open())
  List<Widget> _buildResults() {
    final q = _query.text.trim();
    if (widget.docs.isEmpty) {
      return const [
        EmptyState(
          icon: Icons.search_off,
          message: '먼저 PDF를 등록해 주세요.\n[자료함] 탭에서 추가할 수 있습니다.',
        ),
      ];
    }
    if (q.isEmpty) return const [];
    if (_hits.isEmpty) {
      final scoped = !_scope.isAll;
      return [
        EmptyState(
          icon: Icons.search_off,
          message: scoped
              ? "고른 범위에 '$q'와(과) 일치하는 페이지가 없어요."
              : "'$q'와(과) 일치하는 페이지가 없어요.",
        ),
      ];
    }
    final byId = {for (final d in widget.docs) d.id: d};
    return [
      SectionTitle('검색 결과 ${_hits.length}건'),
      for (final hit in _hits)
        if (byId[hit.docId] case final doc?)
          SearchResultCard(
            title: doc.title,
            page: '${hit.pageNo}쪽',
            snippet: hit.snippet,
            ranges: SearchEngine.matchRanges(hit.snippet, hit.terms),
            onTap: () => widget.onOpen(doc, hit.pageNo, hit.terms),
          ),
    ];
  }
}

/// 검색 결과 카드.
class SearchResultCard extends StatelessWidget {
  const SearchResultCard({
    super.key,
    required this.title,
    required this.page,
    required this.snippet,
    required this.ranges,
    required this.onTap,
  });

  final String title;
  final String page;
  final String snippet;
  final List<(int, int)> ranges;
  final VoidCallback onTap;

  /// [기능] 문서 제목·쪽 표시·강조된 미리보기 글(최대 3줄)로 된 결과 카드를 그린다.
  /// [UI/UX] 테두리 있는 카드로 보이고, 누르면 onTap(뷰어 열기)이 실행된다.
  /// [이전] Flutter 프레임워크(_SearchTabState._buildResults()에서 위젯 생성 시)
  /// [이후] StatusPill, HighlightedText, onTap 콜백
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Material(
        color: cs.surfaceContainerLowest,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: cs.outlineVariant),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.picture_as_pdf_outlined,
                      size: 18,
                      color: cs.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    StatusPill(page, tone: PillTone.primary),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
                DefaultTextStyle.merge(
                  style: theme.textTheme.bodyMedium,
                  child: HighlightedText(
                    text: snippet,
                    ranges: ranges,
                    maxLines: 3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
