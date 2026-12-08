// [파일] lib/ui/scope_picker.dart
// [역할] 검색 범위(폴더 하나 + 그 안의 파일들)를 나타내는 SearchScope 값과, 그 범위를 고르는
//        폴더 칩·파일 선택 시트 위젯. 검색 탭(단어 검색)과 홈 탭(AI 질문)이 함께 쓴다.
import 'package:material_ui/material_ui.dart';

import '../db.dart';
import '../library.dart';
import 'common.dart';

/// 검색 범위: 폴더 하나(없으면 전체)와 그 안에서 고른 파일들(없으면 모든 파일).
@immutable
class SearchScope {
  const SearchScope({this.folderId, this.docIds = const {}});

  /// [기능] 전체 폴더·모든 파일 범위(기본값).
  static const all = SearchScope();

  /// 찾을 폴더의 id. null이면 전체.
  final int? folderId;

  /// 고른 파일의 id. 비어 있으면 폴더의 모든 파일.
  final Set<int> docIds;

  /// [기능] 폴더도 파일도 고르지 않은 '전체' 범위인지 알려 준다.
  /// [UI/UX] 결과가 없을 때 "고른 범위에 ..." 문구를 쓸지 정한다.
  /// [이전] _SearchTabState._buildResults()
  /// [이후] 없음(값만 돌려준다)
  bool get isAll => folderId == null && docIds.isEmpty;

  /// 고른 폴더에 들어 있는 문서(파일 고르기 목록).
  /// [기능] 문서 목록에서 이 범위의 폴더에 속한 문서만 골라 돌려준다(폴더가 없으면 전부).
  /// [UI/UX] 파일 선택 시트에 고른 폴더의 파일만 보이게 한다.
  /// [이전] docsIn(), withFolder(), fitTo(), ScopePicker._pickFiles()
  /// [이후] 없음(값만 돌려준다)
  List<PdfDoc> folderDocs(List<PdfDoc> docs) => [
    for (final d in docs)
      if (folderId == null || d.folderId == folderId) d,
  ];

  /// 이 범위에서 찾을 문서.
  /// [기능] 폴더 문서 중 고른 파일만(고른 게 없으면 폴더 전체) 돌려준다.
  /// [UI/UX] AI 질문이 고른 범위의 문서에서만 근거를 찾게 하고, 파일 칩 이름을 정한다.
  /// [이전] _AskTabState._scoped, ScopePicker.fileLabel
  /// [이후] folderDocs()
  List<PdfDoc> docsIn(List<PdfDoc> docs) {
    final inFolder = folderDocs(docs);
    return docIds.isEmpty
        ? inFolder
        : [
            for (final d in inFolder)
              if (docIds.contains(d.id)) d,
          ];
  }

  /// 폴더를 바꾼다. 고른 파일 중 새 폴더에 있는 것만 남긴다.
  /// [기능] 폴더 id를 바꾼 새 범위를 만들되, 고른 파일 중 새 폴더에 속한 것만 남겨 돌려준다.
  /// [UI/UX] 폴더 칩을 바꿔도 맞지 않는 파일 선택이 자동으로 빠진다.
  /// [이전] ScopePicker.build()의 FolderChips onSelected
  /// [이후] folderDocs()
  SearchScope withFolder(int? id, List<PdfDoc> docs) {
    final next = SearchScope(folderId: id);
    final inFolder = {for (final d in next.folderDocs(docs)) d.id};
    return SearchScope(
      folderId: id,
      docIds: docIds.where(inFolder.contains).toSet(),
    );
  }

  /// [기능] 폴더는 그대로 두고 고른 파일 id만 바꾼 새 범위를 돌려준다.
  /// [UI/UX] 파일 선택 시트에서 고른 파일로 검색 범위가 바뀐다.
  /// [이전] ScopePicker._pickFiles()
  /// [이후] 없음(값만 돌려준다)
  SearchScope withDocs(Set<int> ids) =>
      SearchScope(folderId: folderId, docIds: ids);

  /// 문서나 폴더가 바뀐 뒤에 맞춘다. 지워진 폴더는 전체로,
  /// 지워졌거나 다른 폴더로 간 파일은 고른 목록에서 뺀다.
  /// [기능] 현재 문서·폴더 목록에 맞게 폴더와 고른 파일을 정리한 새 범위를 돌려준다.
  /// [UI/UX] 자료함이 바뀌어도 검색 범위가 없는 폴더·파일을 가리키지 않게 한다.
  /// [이전] _SearchTabState.didUpdateWidget(), _AskTabState.didUpdateWidget()
  /// [이후] folderDocs()
  SearchScope fitTo(List<PdfDoc> docs, List<DocFolder> folders) {
    final folder = folders.any((f) => f.id == folderId) ? folderId : null;
    // 남은 파일 중 고른 것만 남긴다. 아무것도 안 남으면 모든 파일이다.
    final remaining = {
      for (final d in SearchScope(folderId: folder).folderDocs(docs)) d.id,
    };
    return SearchScope(
      folderId: folder,
      docIds: docIds.where(remaining.contains).toSet(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SearchScope &&
      other.folderId == folderId &&
      other.docIds.length == docIds.length &&
      other.docIds.containsAll(docIds);

  @override
  int get hashCode => Object.hash(folderId, Object.hashAllUnordered(docIds));
}

/// 검색 범위 고르기: 폴더 칩 한 줄과 파일 고르기 칩.
/// 단어 검색과 AI 검색이 같이 쓴다.
class ScopePicker extends StatelessWidget {
  const ScopePicker({
    super.key,
    required this.docs,
    required this.folders,
    required this.scope,
    required this.onChanged,
  });

  final List<PdfDoc> docs;
  final List<DocFolder> folders;
  final SearchScope scope;
  final ValueChanged<SearchScope> onChanged;

  /// 파일 칩에 쓸 이름: 모든 파일, 파일 하나의 제목, 또는 "파일 N개".
  /// [기능] 고른 파일 수에 따라 파일 칩에 표시할 문구를 돌려준다.
  /// [UI/UX] 파일 고르기 칩에 '모든 파일'·파일 제목·'파일 n개'가 보인다.
  /// [이전] ScopePicker.build()
  /// [이후] SearchScope.docsIn()
  String get fileLabel {
    final chosen = scope.docsIn(docs);
    if (scope.docIds.isEmpty) return '모든 파일';
    if (chosen.length == 1) return chosen.single.title;
    return '파일 ${chosen.length}개';
  }

  /// [기능] 고른 폴더의 파일 선택 시트를 띄우고, 고른 파일 id로 범위를 바꿔 onChanged에 알린다.
  /// [UI/UX] 파일 칩을 누르면 체크박스 목록 시트가 올라오고, 적용하면 검색 범위가 바뀐다.
  /// [이전] 사용자가 파일 고르기 칩을 누를 때(ActionChip onPressed)
  /// [이후] showModalBottomSheet(→ _FileSheet), SearchScope.folderDocs(), SearchScope.withDocs(),
  ///      onChanged(→ _SearchTabState._setScope() / AskTab의 범위 변경)
  Future<void> _pickFiles(BuildContext context) async {
    final picked = await showModalBottomSheet<Set<int>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FileSheet(
        docs: scope.folderDocs(docs),
        folders: folders,
        folderName:
            folders.where((f) => f.id == scope.folderId).firstOrNull?.name ??
            '전체',
        initial: scope.docIds,
      ),
    );
    if (picked == null) return;
    onChanged(scope.withDocs(picked));
  }

  /// [기능] 폴더 칩 한 줄과 그 아래 파일 고르기 칩을 그린다.
  /// [UI/UX] 폴더 칩을 누르면 폴더 범위가, 파일 칩을 누르면 파일 선택 시트가 열린다.
  /// [이전] Flutter 프레임워크(SearchTab.build()/AskTab.build()에서 위젯 생성 시)
  /// [이후] FolderChips, SearchScope.withFolder(), fileLabel, _pickFiles()
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FolderChips(
          folders: folders,
          selected: scope.folderId,
          onSelected: (f) => onChanged(scope.withFolder(f?.id, docs)),
        ),
        const SizedBox(height: AppSpace.xs),
        ActionChip(
          key: const Key('fileFilter'),
          tooltip: '검색할 파일 고르기',
          avatar: const Icon(Icons.description_outlined, size: 18),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  fileLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(Icons.arrow_drop_down, size: 18),
            ],
          ),
          onPressed: () => _pickFiles(context),
        ),
      ],
    );
  }
}

/// 파일을 여러 개 고르는 시트. "모든 파일"을 누르면 바로 닫히고,
/// 파일을 고른 뒤에는 "적용"을 눌러 닫는다.
class _FileSheet extends StatefulWidget {
  const _FileSheet({
    required this.docs,
    required this.folders,
    required this.folderName,
    required this.initial,
  });

  final List<PdfDoc> docs;
  final List<DocFolder> folders;
  final String folderName;
  final Set<int> initial;

  @override
  State<_FileSheet> createState() => _FileSheetState();
}

/// [클래스] _FileSheet의 상태. 시트 안에서 체크한 파일 id를 들고 있다.
class _FileSheetState extends State<_FileSheet> {
  /// [기능] 지금 체크된 파일 id(처음엔 기존 선택).
  late final Set<int> _chosen = {...widget.initial};

  /// [기능] '모든 파일' 항목, 파일별 체크박스, 적용 버튼이 있는 시트를 그린다.
  /// [UI/UX] '모든 파일'을 누르면 바로 닫히고, 파일을 체크한 뒤 "n개 파일에서 찾기"를 누르면 닫힌다.
  /// [이전] Flutter 프레임워크(ScopePicker._pickFiles()의 showModalBottomSheet로 생성 시)
  /// [이후] Navigator.pop(고른 id 집합을 ScopePicker._pickFiles()로 돌려줌)
  @override
  Widget build(BuildContext context) {
    final folderNames = {for (final f in widget.folders) f.id: f.name};
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    leading: const Icon(Icons.folder_copy_outlined),
                    title: const Text('모든 파일'),
                    subtitle: Text(
                      '${widget.folderName} · ${widget.docs.length}개',
                    ),
                    selected: _chosen.isEmpty,
                    onTap: () => Navigator.pop(context, <int>{}),
                  ),
                  for (final d in widget.docs)
                    CheckboxListTile(
                      value: _chosen.contains(d.id),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        d.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(folderNames[d.folderId] ?? ''),
                      onChanged: (on) => setState(() {
                        on == true ? _chosen.add(d.id) : _chosen.remove(d.id);
                      }),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.screen,
                AppSpace.sm,
                AppSpace.screen,
                AppSpace.sm,
              ),
              child: FilledButton(
                onPressed: () => Navigator.pop(context, {..._chosen}),
                child: Text(
                  _chosen.isEmpty ? '모든 파일에서 찾기' : '${_chosen.length}개 파일에서 찾기',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
