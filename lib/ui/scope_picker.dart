import 'package:material_ui/material_ui.dart';

import '../db.dart';
import '../library.dart';
import 'common.dart';

/// 검색 범위: 폴더 하나(없으면 전체)와 그 안에서 고른 파일들(없으면 모든 파일).
@immutable
class SearchScope {
  const SearchScope({this.folderId, this.docIds = const {}});

  static const all = SearchScope();

  /// 찾을 폴더의 id. null이면 전체.
  final int? folderId;

  /// 고른 파일의 id. 비어 있으면 폴더의 모든 파일.
  final Set<int> docIds;

  bool get isAll => folderId == null && docIds.isEmpty;

  /// 고른 폴더에 들어 있는 문서(파일 고르기 목록).
  List<PdfDoc> folderDocs(List<PdfDoc> docs) => [
    for (final d in docs)
      if (folderId == null || d.folderId == folderId) d,
  ];

  /// 이 범위에서 찾을 문서.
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
  SearchScope withFolder(int? id, List<PdfDoc> docs) {
    final next = SearchScope(folderId: id);
    final inFolder = {for (final d in next.folderDocs(docs)) d.id};
    return SearchScope(
      folderId: id,
      docIds: docIds.where(inFolder.contains).toSet(),
    );
  }

  SearchScope withDocs(Set<int> ids) =>
      SearchScope(folderId: folderId, docIds: ids);

  /// 문서나 폴더가 바뀐 뒤에 맞춘다. 지워진 폴더는 전체로,
  /// 지워졌거나 다른 폴더로 간 파일은 고른 목록에서 뺀다.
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
  String get fileLabel {
    final chosen = scope.docsIn(docs);
    if (scope.docIds.isEmpty) return '모든 파일';
    if (chosen.length == 1) return chosen.single.title;
    return '파일 ${chosen.length}개';
  }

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

class _FileSheetState extends State<_FileSheet> {
  late final Set<int> _chosen = {...widget.initial};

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
