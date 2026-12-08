// [파일] lib/ui/document_tab.dart
// [역할] 자료함 탭 화면. 폴더별 PDF 목록과 색인 상태를 보여 주고, PDF 추가·이동·삭제와
//        폴더 만들기·이름 바꾸기·삭제를 받아 AppShell의 콜백으로 넘긴다.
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

/// [클래스] DocumentTab의 상태. 지금 보고 있는 폴더를 기억하고 목록·메뉴·대화상자를 그린다.
class _DocumentTabState extends State<DocumentTab> {
  /// [기능] 팝업 메뉴 값: 삭제.
  static const _remove = 'remove';

  /// [기능] 팝업 메뉴 값: 폴더 이동.
  static const _move = 'move';

  /// [기능] 팝업 메뉴 값: 이름 바꾸기.
  static const _rename = 'rename';

  /// 보고 있는 폴더의 id. null이면 전체.
  int? _folderId;

  /// [기능] _folderId에 해당하는 폴더를 찾아 돌려준다. 없으면(전체 보기·지워진 폴더) null.
  /// [UI/UX] 폴더 칩으로 고른 폴더만 목록에 보이게 한다.
  /// [이전] didUpdateWidget(), _add(), build()
  /// [이후] 없음(값만 돌려준다)
  DocFolder? get _folder =>
      widget.folders.where((f) => f.id == _folderId).firstOrNull;

  /// [기능] 부모가 새 폴더 목록을 주면, 보고 있던 폴더가 사라졌는지 보고 전체 보기로 돌린다.
  /// [UI/UX] 보던 폴더를 지워도 빈 화면 대신 전체 목록이 보인다.
  /// [이전] Flutter 프레임워크(부모 AppShell이 다시 그려 새 위젯을 줄 때)
  /// [이후] _folder
  @override
  void didUpdateWidget(DocumentTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 보고 있던 폴더가 지워졌으면 전체로 돌아간다.
    if (_folder == null) _folderId = null;
  }

  /// 이름을 받아 폴더를 만들거나([editing]이 null) 이름을 바꾼다.
  /// 만들었으면 그 폴더를 돌려준다.
  /// [기능] 폴더 이름 대화상자를 띄워 이름을 받고, 편집이면 이름 변경, 아니면 새 폴더 생성을 요청한다.
  /// [UI/UX] '새 폴더'/'폴더 이름 바꾸기' 입력 창이 뜨고, 잘못된 이름이면 창 안에 오류가 보인다.
  /// [이전] _createFolder(), _pickFolder(), _sectionTitle()의 '이름 바꾸기' 메뉴
  /// [이후] showDialog(→ _FolderNameDialog), DocumentTab.folderNameError, onRenameFolder,
  ///      onCreateFolder(→ _AppShellState._renameFolder()/_createFolder())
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
  /// [기능] 이름을 받아 폴더를 만들고, 만들어졌으면 그 폴더를 선택 상태로 바꾼다.
  /// [UI/UX] '새 폴더' 칩을 누르면 이름 입력 후 새 폴더 화면으로 바로 이동한다.
  /// [이전] 사용자가 '새 폴더' ActionChip을 누를 때(onPressed)
  /// [이후] _askFolderName()
  Future<void> _createFolder() async {
    final created = await _askFolderName();
    if (created != null && mounted) setState(() => _folderId = created.id);
  }

  /// [기능] 폴더 안 자료 수를 세어 삭제 확인 창을 띄우고, 확인하면 폴더 삭제를 요청한다.
  /// [UI/UX] "자료 n개는 '강의 자료' 폴더로 옮깁니다" 안내가 담긴 확인 창이 뜬다.
  /// [이전] _sectionTitle()의 '폴더 삭제' 메뉴
  /// [이후] showDialog(→ AlertDialog), onDeleteFolder(→ _AppShellState._deleteFolder())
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
  /// [기능] 폴더 목록 바텀시트를 띄워 고른 폴더를 돌려준다. '새 폴더 만들기'면 이름을 받아 만든다.
  /// [UI/UX] 아래에서 폴더 목록 시트가 올라오고, 현재 폴더는 체크 표시로 비활성화된다.
  /// [이전] _add(), _moveDoc()
  /// [이후] showModalBottomSheet(→ 폴더 목록 ListView), folderIcon(), _askFolderName()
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
  /// [기능] 추가할 폴더를 정한 뒤(보고 있는 폴더 또는 시트에서 선택) PDF 추가를 요청한다.
  /// [UI/UX] 'PDF 추가' 버튼 → (전체 보기면 폴더 선택 시트) → 파일 선택 창.
  /// [이전] 사용자가 'PDF 추가' 버튼(떠 있는 버튼·빈 화면 버튼)을 누를 때(onPressed)
  /// [이후] _pickFolder(), onAdd(→ _AppShellState._addPdf())
  Future<void> _add() async {
    final folder = _folder ?? await _pickFolder('어느 폴더에 추가할까요?');
    if (folder == null) return;
    widget.onAdd?.call(folder);
  }

  /// [기능] 옮길 폴더를 시트에서 고르게 하고, 고르면 문서 이동을 요청한다.
  /// [UI/UX] 문서 메뉴의 '폴더 이동' → 폴더 선택 시트 → 문서가 그 폴더로 옮겨진다.
  /// [이전] _row()의 '폴더 이동' 팝업 메뉴
  /// [이후] _pickFolder(), onMove(→ _AppShellState._move())
  Future<void> _moveDoc(PdfDoc doc) async {
    final folder = await _pickFolder('어느 폴더로 옮길까요?', current: doc.folderId);
    if (folder != null) widget.onMove(doc, folder);
  }

  /// [기능] 폴더별 문서 수를 세고 머리글·색인 진행·폴더 칩·폴더별 문서 카드·추가 버튼을 그린다.
  /// [UI/UX] 자료함 화면 전체. 문서가 없으면 빈 화면 안내와 'PDF 추가' 버튼, 있으면 떠 있는 추가 버튼.
  /// [이전] Flutter 프레임워크(위젯 생성 시, setState 후 다시 그릴 때)
  /// [이후] IndexProgress, FolderChips, EmptyState, _sectionTitle(), _row(), _add(), _createFolder()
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
  /// [기능] 폴더 이름과 문서 수로 섹션 제목을 만들고, 기본 폴더가 아니면 폴더 메뉴를 붙인다.
  /// [UI/UX] 폴더 섹션 머리에 "강의명 n개"와 ⋯ 메뉴(이름 바꾸기/폴더 삭제)가 보인다.
  /// [이전] build()
  /// [이후] SectionTitle, _askFolderName(), _confirmDeleteFolder()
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

  /// [기능] 문서 한 줄(아이콘·제목·쪽수 또는 스캔본/색인 미완료 표시·더보기 메뉴)을 만든다.
  /// [UI/UX] 색인된 문서를 누르면 뷰어가, 미완료 문서를 누르면 이어서 색인이 시작된다.
  ///      색인 중에는 삭제가 막힌다.
  /// [이전] build()
  /// [이후] onOpen(→ _AppShellState._open()), onResume(→ _resume()), _moveDoc(),
  ///      onRemove(→ _AppShellState._confirmRemove())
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

/// [클래스] _FolderNameDialog의 상태. 입력 컨트롤러와 오류 문구를 들고 있다.
class _FolderNameDialogState extends State<_FolderNameDialog> {
  /// [기능] 폴더 이름 입력 컨트롤러(이름 바꾸기면 기존 이름으로 시작).
  late final _name = TextEditingController(text: widget.editing?.name);

  /// [기능] 입력 칸 아래에 보일 오류 문구. 없으면 null.
  String? _error;

  /// [기능] 대화상자가 닫힐 때 입력 컨트롤러를 정리한다.
  /// [UI/UX] 없음
  /// [이전] Flutter 프레임워크(위젯이 화면에서 사라질 때)
  /// [이후] 없음
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// [기능] 입력한 이름을 검사해 문제가 있으면 오류를 띄우고, 괜찮으면 다듬은 이름으로 창을 닫는다.
  /// [UI/UX] 중복·빈 이름이면 입력 칸 아래 빨간 오류가 보이고, 맞으면 창이 닫힌다.
  /// [이전] 사용자가 '만들기/바꾸기' 버튼을 누르거나 키보드 완료를 누를 때(onPressed, onSubmitted)
  /// [이후] _FolderNameDialog.validate(→ DocumentTab.folderNameError → PdfLibrary.folderNameError())
  void _submit() {
    final error = widget.validate(_name.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, _name.text.trim());
  }

  /// [기능] 폴더 이름 입력 칸과 취소/만들기(바꾸기) 버튼이 있는 대화상자를 그린다.
  /// [UI/UX] '강의명' 입력 칸(최대 길이 제한, 예시 문구)이 있는 창. 입력을 고치면 오류가 사라진다.
  /// [이전] Flutter 프레임워크(위젯 생성 시, setState 후 다시 그릴 때)
  /// [이후] _submit()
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
