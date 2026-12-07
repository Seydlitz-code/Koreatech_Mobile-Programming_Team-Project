import 'package:material_ui/material_ui.dart';

import '../db.dart';
import '../library.dart';
import 'common.dart';

/// 자료함 탭: 폴더(대학요람 / 강의 자료 / 강의명으로 만든 폴더)별 PDF 목록,
/// 색인 상태, 문서 추가·이동·삭제, 폴더 만들기·이름 바꾸기·삭제.
class DocumentTab extends StatefulWidget {
  const DocumentTab({
    super.key,
    required this.docs,
    required this.folders,
    required this.job,
    required this.onAdd,
    required this.onOpen,
    required this.onResume,
    required this.onMove,
    required this.onRemove,
    required this.folderNameError,
    required this.onCreateFolder,
    required this.onRenameFolder,
    required this.onDeleteFolder,
    this.onRestoreHandbooks,
  });

  final List<PdfDoc> docs;

  /// 모든 폴더(대학요람, 강의 자료, 만든 순서대로 강의 폴더).
  final List<DocFolder> folders;
  final IndexJob? job;

  /// 고른 폴더에 PDF를 추가한다. 색인 중이면 null(버튼 비활성).
  final void Function(DocFolder folder)? onAdd;
  final void Function(PdfDoc doc) onOpen;
  final void Function(PdfDoc doc) onResume;
  final void Function(PdfDoc doc, DocFolder folder) onMove;
  final void Function(PdfDoc doc) onRemove;

  /// 폴더 이름을 쓸 수 없는 이유(쓸 수 있으면 null). 이름을 바꿀 때는 그 폴더를 준다.
  final String? Function(String name, DocFolder? editing) folderNameError;

  /// 새 폴더를 만들어 돌려준다. 만들지 못하면 null.
  final DocFolder? Function(String name) onCreateFolder;
  final void Function(DocFolder folder, String name) onRenameFolder;
  final void Function(DocFolder folder) onDeleteFolder;

  /// 지운 기본 대학요람을 다시 넣는다. 지운 것이 없거나 색인 중이면 null.
  final VoidCallback? onRestoreHandbooks;

  @override
  State<DocumentTab> createState() => _DocumentTabState();
}

/// 폴더 고르기 시트에서 "새 폴더"를 눌렀다는 표시.
const _newFolder = DocFolder(id: -1, name: '', kind: FolderKind.course);

class _DocumentTabState extends State<DocumentTab> {
  static const _remove = 'remove';
  static const _move = 'move';
  static const _rename = 'rename';

  /// 보고 있는 폴더의 id. null이면 전체.
  int? _folderId;

  DocFolder? get _folder =>
      widget.folders.where((f) => f.id == _folderId).firstOrNull;

  @override
  void didUpdateWidget(DocumentTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 보고 있던 폴더가 지워졌으면 전체로 돌아간다.
    if (_folder == null) _folderId = null;
  }

  /// 이름을 받아 폴더를 만들거나([editing]이 null) 이름을 바꾼다.
  /// 만들었으면 그 폴더를 돌려준다.
  Future<DocFolder?> _askFolderName({DocFolder? editing}) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _FolderNameDialog(
        editing: editing,
        validate: (name) => widget.folderNameError(name, editing),
      ),
    );
    if (name == null || !mounted) return null;
    if (editing != null) {
      widget.onRenameFolder(editing, name);
      return null;
    }
    return widget.onCreateFolder(name);
  }

  /// 새 폴더를 만들고 바로 그 폴더를 보여 준다.
  Future<void> _createFolder() async {
    final created = await _askFolderName();
    if (created != null && mounted) setState(() => _folderId = created.id);
  }

  Future<void> _confirmDeleteFolder(DocFolder folder) async {
    final count = widget.docs.where((d) => d.folderId == folder.id).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('폴더 삭제'),
        content: Text(
          count == 0
              ? "'${folder.name}' 폴더를 삭제할까요?"
              : "'${folder.name}' 폴더를 삭제할까요?\n"
                    "들어 있는 자료 $count개는 지우지 않고 '강의 자료' 폴더로 옮깁니다.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('폴더 삭제'),
          ),
        ],
      ),
    );
    if (ok == true) widget.onDeleteFolder(folder);
  }

  /// 폴더 하나를 고르게 한다. [current]는 지금 폴더라 고를 수 없게 표시한다.
  /// "새 폴더"를 누르면 이름을 받아 만든 폴더를 돌려준다.
  Future<DocFolder?> _pickFolder(String title, {int? current}) async {
    final picked = await showModalBottomSheet<DocFolder>(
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
                title: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              for (final f in widget.folders)
                ListTile(
                  leading: IconTile(folderIcon(f)),
                  title: Text(
                    f.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: f.id == current ? const Icon(Icons.check) : null,
                  enabled: f.id != current,
                  onTap: () => Navigator.pop(context, f),
                ),
              ListTile(
                leading: const IconTile(
                  Icons.create_new_folder_outlined,
                  tone: PillTone.neutral,
                ),
                title: const Text('새 폴더 만들기'),
                onTap: () => Navigator.pop(context, _newFolder),
              ),
              const SizedBox(height: AppSpace.sm),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return null;
    return identical(picked, _newFolder) ? _askFolderName() : picked;
  }

  /// 보고 있는 폴더에 추가한다. 전체를 보고 있으면 폴더를 묻는다.
  Future<void> _add() async {
    final folder = _folder ?? await _pickFolder('어느 폴더에 추가할까요?');
    if (folder == null) return;
    widget.onAdd?.call(folder);
  }

  Future<void> _moveDoc(PdfDoc doc) async {
    final folder = await _pickFolder('어느 폴더로 옮길까요?', current: doc.folderId);
    if (folder != null) widget.onMove(doc, folder);
  }

  @override
  Widget build(BuildContext context) {
    final docs = widget.docs;
    final job = widget.job;
    final folder = _folder;
    final onAdd = widget.onAdd == null ? null : _add;
    final counts = {
      for (final f in widget.folders)
        f.id: docs.where((d) => d.folderId == f.id).length,
    };
    final visible = folder == null ? docs.length : counts[folder.id]!;

    final list = ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.sm,
        AppSpace.screen,
        96, // 떠 있는 추가 버튼 자리
      ),
      children: [
        const PageHeader(
          title: '자료함',
          subtitle: '강의자료·대학요람 PDF를 등록하면 질문과 검색에 쓰입니다.',
        ),
        if (job != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.lg),
            child: IndexProgress(job: job),
          ),
        FolderChips(
          folders: widget.folders,
          selected: _folderId,
          counts: counts,
          onSelected: (f) => setState(() => _folderId = f?.id),
          trailing: ActionChip(
            avatar: const Icon(Icons.create_new_folder_outlined, size: 18),
            label: const Text('새 폴더'),
            tooltip: '강의명으로 폴더 만들기',
            onPressed: _createFolder,
          ),
        ),
        const SizedBox(height: AppSpace.md),
        // 한 폴더를 볼 때는 비어 있어도 제목(과 폴더 메뉴)을 보여 준다.
        if (folder != null) _sectionTitle(folder, counts[folder.id]!),
        if (visible == 0)
          EmptyState(
            icon: Icons.folder_open,
            message: folder == null
                ? '등록된 문서가 없습니다.\nPDF를 추가하면 내용으로 검색할 수 있어요.'
                : "'${folder.name}' 폴더에 자료가 없습니다.\nPDF를 추가해 보세요.",
            action: FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('PDF 추가'),
            ),
          )
        else
          for (final f in folder == null ? widget.folders : [folder])
            if (counts[f.id]! > 0) ...[
              if (folder == null) _sectionTitle(f, counts[f.id]!),
              GroupCard(
                children: [
                  for (final doc in docs)
                    if (doc.folderId == f.id) _row(context, doc),
                ],
              ),
              const SizedBox(height: AppSpace.lg),
            ],
        if (widget.onRestoreHandbooks != null &&
            (folder == null || folder.kind == FolderKind.handbook))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: widget.onRestoreHandbooks,
              icon: const Icon(Icons.restore),
              label: const Text('기본 대학요람 다시 받기'),
            ),
          ),
      ],
    );
    // 보이는 문서가 없으면 빈 화면의 버튼으로 추가한다.
    if (visible == 0) return list;
    return Stack(
      children: [
        Positioned.fill(child: list),
        Positioned(
          right: AppSpace.lg,
          bottom: AppSpace.lg,
          child: Opacity(
            opacity: onAdd == null ? 0.5 : 1,
            child: FloatingActionButton.extended(
              heroTag: 'addPdf',
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('PDF 추가'),
            ),
          ),
        ),
      ],
    );
  }

  /// "폴더 이름 N개". 사용자가 만든 폴더면 이름 바꾸기·삭제 메뉴가 붙는다.
  Widget _sectionTitle(DocFolder f, int count) => SectionTitle(
    '${f.name} $count개',
    trailing: f.isBuiltIn
        ? null
        : PopupMenuButton<String>(
            tooltip: '폴더 메뉴',
            icon: const Icon(Icons.more_horiz),
            onSelected: (v) => v == _rename
                ? _askFolderName(editing: f)
                : _confirmDeleteFolder(f),
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _rename,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.edit_outlined),
                  title: Text('이름 바꾸기'),
                ),
              ),
              PopupMenuItem(
                value: _remove,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.delete_outline),
                  title: Text('폴더 삭제'),
                ),
              ),
            ],
          ),
  );

  Widget _row(BuildContext context, PdfDoc doc) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final busy = widget.job != null;
    return ListTile(
      leading: IconTile(
        Icons.picture_as_pdf_outlined,
        tone: doc.isIndexed ? PillTone.primary : PillTone.warn,
      ),
      title: Text(
        doc.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleSmall,
      ),
      subtitle: doc.isScanned
          ? Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${doc.pageCount}쪽',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const StatusPill('스캔본: 글자가 없어 검색되지 않아요', tone: PillTone.warn),
                ],
              ),
            )
          : doc.isIndexed
          ? Text(
              '${doc.pageCount}쪽',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            )
          : Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StatusPill(
                    '색인 미완료 ${doc.indexedPages}/${doc.pageCount}쪽',
                    tone: PillTone.warn,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '눌러서 이어서 색인',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
      onTap: doc.isIndexed
          ? () => widget.onOpen(doc)
          : (busy ? null : () => widget.onResume(doc)),
      trailing: PopupMenuButton<String>(
        tooltip: '더보기',
        icon: const Icon(Icons.more_vert),
        onSelected: (v) => v == _move ? _moveDoc(doc) : widget.onRemove(doc),
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: _move,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.drive_file_move_outlined),
              title: Text('폴더 이동'),
            ),
          ),
          PopupMenuItem(
            value: _remove,
            enabled: !busy,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              enabled: !busy,
              leading: const Icon(Icons.delete_outline),
              title: const Text('삭제'),
            ),
          ),
        ],
      ),
    );
  }
}

/// 폴더 이름 입력(새 폴더 / 이름 바꾸기). 쓸 수 있는 이름이면 그 이름으로 닫힌다.
class _FolderNameDialog extends StatefulWidget {
  const _FolderNameDialog({required this.editing, required this.validate});

  final DocFolder? editing;
  final String? Function(String name) validate;

  @override
  State<_FolderNameDialog> createState() => _FolderNameDialogState();
}

class _FolderNameDialogState extends State<_FolderNameDialog> {
  late final _name = TextEditingController(text: widget.editing?.name);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final error = widget.validate(_name.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, _name.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.editing == null ? '새 폴더' : '폴더 이름 바꾸기'),
      content: TextField(
        key: const Key('folderName'),
        controller: _name,
        autofocus: true,
        maxLength: PdfLibrary.maxFolderName,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: '강의명',
          hintText: '예: 모바일프로그래밍',
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.editing == null ? '만들기' : '바꾸기'),
        ),
      ],
    );
  }
}
