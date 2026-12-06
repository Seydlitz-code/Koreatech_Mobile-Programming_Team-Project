import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../db.dart';
import '../library.dart';
import '../search.dart';
import 'common.dart';
import 'highlighted_text.dart';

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

class _SearchTabState extends State<SearchTab> {
  final _query = TextEditingController();
  Timer? _debounce;
  List<SearchHit> _hits = const [];

  /// 찾을 폴더의 id. null이면 전체.
  int? _folderId;

  DocFolder? get _folder =>
      widget.folders.where((f) => f.id == _folderId).firstOrNull;

  /// 찾을 파일. null이면 고른 폴더의 모든 파일.
  int? _docId;

  /// 고른 폴더에 들어 있는 문서(파일 고르기 목록).
  List<PdfDoc> get _folderDocs => [
    for (final d in widget.docs)
      if (_folderId == null || d.folderId == _folderId) d,
  ];

  @override
  void didUpdateWidget(SearchTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 문서나 폴더가 추가·삭제·이동·색인되면 결과도 다시 계산한다.
    if (!identical(oldWidget.docs, widget.docs) ||
        !identical(oldWidget.folders, widget.folders)) {
      // 고른 폴더가 지워졌으면 전체로, 고른 파일이 지워졌거나 다른 폴더로 갔으면 모든 파일로 되돌린다.
      if (_folder == null) _folderId = null;
      if (!_folderDocs.any((d) => d.id == _docId)) _docId = null;
      _hits = _search();
    }
  }

  List<SearchHit> _search() {
    final q = _query.text.trim();
    return q.isEmpty
        ? const []
        : widget.engine.search(q, docId: _docId, folderId: _folderId);
  }

  void _selectFolder(DocFolder? folder) {
    setState(() {
      _folderId = folder?.id;
      if (!_folderDocs.any((d) => d.id == _docId)) _docId = null;
      _hits = _search();
    });
  }

  Future<void> _pickFile() async {
    final docs = _folderDocs;
    final folderNames = {for (final f in widget.folders) f.id: f.name};
    // 고른 값을 감싸서 "모든 파일"(null)과 그냥 닫기를 구분한다.
    final picked = await showModalBottomSheet<({int? docId})>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: const Icon(Icons.folder_copy_outlined),
                title: const Text('모든 파일'),
                subtitle: Text('${_folder?.name ?? '전체'} · ${docs.length}개'),
                selected: _docId == null,
                onTap: () => Navigator.pop(context, (docId: null)),
              ),
              for (final d in docs)
                ListTile(
                  leading: const Icon(Icons.picture_as_pdf_outlined),
                  title: Text(
                    d.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(folderNames[d.folderId] ?? ''),
                  selected: _docId == d.id,
                  onTap: () => Navigator.pop(context, (docId: d.id)),
                ),
              const SizedBox(height: AppSpace.sm),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _docId = picked.docId;
      _hits = _search();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQueryChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _runSearch);
    setState(() {}); // 지우기 버튼 표시 갱신
  }

  void _runSearch() {
    _debounce?.cancel();
    setState(() => _hits = _search());
  }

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
          FolderChips(
            folders: widget.folders,
            selected: _folderId,
            onSelected: _selectFolder,
          ),
          const SizedBox(height: AppSpace.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              key: const Key('fileFilter'),
              tooltip: '검색할 파일 고르기',
              avatar: const Icon(Icons.description_outlined, size: 18),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      _selectedTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(Icons.arrow_drop_down, size: 18),
                ],
              ),
              onPressed: _pickFile,
            ),
          ),
        ],
        const SizedBox(height: AppSpace.xl),
        ..._buildResults(),
      ],
    );
  }

  String get _selectedTitle =>
      widget.docs.where((d) => d.id == _docId).firstOrNull?.title ?? '모든 파일';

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
      final scoped = _folderId != null || _docId != null;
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
