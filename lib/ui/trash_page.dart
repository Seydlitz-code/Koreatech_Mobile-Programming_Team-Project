// [파일] lib/ui/trash_page.dart
// [역할] 설정의 "휴지통" 화면. 삭제한 문서를 보여 주고 하나씩 또는 여러 개를 골라
//        복원하거나 영구 삭제(휴지통 비우기 포함)한다.
import 'package:material_ui/material_ui.dart';

import '../library.dart';
import 'common.dart';

/// 휴지통: 삭제한 문서를 보관한다. 복원하거나 영구 삭제할 수 있다.
///
/// 항목을 길게 누르면 선택 모드로 들어가 여러 개를 한꺼번에 복원·삭제한다.
class TrashPage extends StatefulWidget {
  const TrashPage({super.key, required this.library});

  final PdfLibrary library;

  @override
  State<TrashPage> createState() => _TrashPageState();
}

/// [클래스] 휴지통 화면의 상태(휴지통 문서 목록과 선택한 문서 id 집합).
class _TrashPageState extends State<TrashPage> {
  /// [기능] 휴지통에 있는 문서 목록.
  late List<PdfDoc> _docs = widget.library.trashed();

  /// [기능] 선택 모드에서 고른 문서 id들.
  final _selected = <int>{};

  /// [기능] 하나라도 골랐으면 선택 모드로 본다.
  bool get _selecting => _selected.isNotEmpty;

  /// [기능] 휴지통 목록을 다시 읽고, 더는 없는 문서의 선택을 지운 뒤 다시 그린다.
  /// [UI/UX] 복원·삭제 직후 목록에서 해당 문서가 사라져 보인다.
  /// [이전] _restore(), _deleteForever()
  /// [이후] PdfLibrary.trashed()
  void _reload() {
    setState(() {
      _docs = widget.library.trashed();
      _selected.removeWhere((id) => !_docs.any((d) => d.id == id));
    });
  }

  /// [기능] doc이 선택돼 있으면 빼고, 아니면 선택에 넣는다.
  /// [UI/UX] 문서를 길게 누르면 선택 모드가 시작되고, 선택 모드에서 누를 때마다 체크가 켜지고 꺼진다.
  /// [이전] 사용자가 문서 줄을 길게 누를 때(onLongPress), 선택 모드에서 누를 때(_TrashRow의 onTap)
  /// [이후] 없음(선택 상태만 바꾼다)
  void _toggle(PdfDoc doc) => setState(() {
    if (!_selected.remove(doc.id)) _selected.add(doc.id);
  });

  /// [기능] 화면이 살아 있으면 이전 스낵바를 닫고 text를 새 스낵바로 띄운다.
  /// [UI/UX] "N개 문서를 복원했습니다." 같은 결과 알림을 화면 아래에 보여 준다.
  /// [이전] _restore(), _deleteForever()
  /// [이후] 없음
  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// [기능] 휴지통 목록 순서대로, 선택한 문서만 골라 돌려준다.
  /// [UI/UX] 선택 모드 위쪽 [선택 복원]/[선택 영구 삭제] 버튼이 고른 문서에만 적용되게 한다.
  /// [이전] _TrashPageState.build()(앱바 선택 버튼의 onPressed)
  /// [이후] 없음(값만 돌려준다)
  List<PdfDoc> get _chosen => [
    for (final d in _docs)
      if (_selected.contains(d.id)) d,
  ];

  /// [기능] docs를 하나씩 휴지통에서 꺼내 원래 자리로 되돌리고, 선택을 비운 뒤 목록을 새로 읽는다.
  /// [UI/UX] 복원한 문서가 휴지통에서 사라지고 "N개 문서를 복원했습니다." 알림이 뜬다.
  ///      설정을 닫으면 자료함에 다시 보인다.
  /// [이전] 사용자가 줄의 [복원] 또는 앱바의 [선택 복원]을 누를 때(onPressed)
  /// [이후] PdfLibrary.restore(), _reload(), _message()
  void _restore(List<PdfDoc> docs) {
    for (final d in docs) {
      widget.library.restore(d);
    }
    _selected.clear();
    _reload();
    _message('${docs.length}개 문서를 복원했습니다.');
  }

  /// [기능] 확인 대화상자(버튼 글자 what)를 띄워 동의하면 docs를 영구 삭제하고, 선택을 비운 뒤 목록을 새로 읽는다.
  /// [UI/UX] "되돌릴 수 없어요" 확인 창을 거친 뒤 문서가 완전히 지워지고 "N개 문서를 영구 삭제했습니다." 알림이 뜬다.
  /// [이전] 사용자가 줄의 [영구 삭제], 앱바의 [선택 영구 삭제] 또는 [휴지통 비우기]를 누를 때(onPressed)
  /// [이후] _confirm(), PdfLibrary.removeAll(), _reload(), _message()
  Future<void> _deleteForever(List<PdfDoc> docs, String what) async {
    final ok = await _confirm(
      title: '영구 삭제',
      body: docs.length == 1
          ? "'${docs.first.title}'을(를) 영구히 지울까요? 되돌릴 수 없어요."
          : '선택한 ${docs.length}개 문서를 영구히 지울까요? 되돌릴 수 없어요.',
      action: what,
    );
    if (!ok) return;
    await widget.library.removeAll(docs);
    _selected.clear();
    _reload();
    _message('${docs.length}개 문서를 영구 삭제했습니다.');
  }

  /// [기능] title·body와 [취소]/[action] 버튼이 있는 확인 대화상자를 띄우고, action을 누를 때만 true를 돌려준다.
  /// [UI/UX] 영구 삭제 전에 한 번 더 묻는 창. 바깥을 눌러 닫아도 취소로 처리된다.
  /// [이전] _deleteForever()
  /// [이후] showDialog(→ AlertDialog), Navigator.pop
  Future<bool> _confirm({
    required String title,
    required String body,
    required String action,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  /// [기능] 선택 모드 여부에 따라 앱바(선택 취소·선택 복원·선택 영구 삭제 / 휴지통 비우기)를 바꾸고,
  ///      비었으면 EmptyState, 아니면 안내 문구와 문서 줄(_TrashRow) 목록을 그린다.
  /// [UI/UX] 휴지통 화면. 평소엔 줄마다 복원·영구 삭제 버튼이 있고, 길게 누르면 "N개 선택" 모드로 바뀌어
  ///      여러 문서를 한꺼번에 처리할 수 있다.
  /// [이전] Flutter 프레임워크(위젯 생성 시, setState 후 다시 그릴 때).
  ///      화면은 _SettingsPageState._open()이 띄운다.
  /// [이후] _restore(), _deleteForever(), _toggle(), _chosen, EmptyState, GroupCard, _TrashRow
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: _selecting
            ? IconButton(
                tooltip: '선택 취소',
                icon: const Icon(Icons.close),
                onPressed: () => setState(_selected.clear),
              )
            : null,
        title: Text(_selecting ? '${_selected.length}개 선택' : '휴지통'),
        actions: [
          if (_selecting) ...[
            IconButton(
              tooltip: '선택 복원',
              icon: const Icon(Icons.restore),
              onPressed: () => _restore(_chosen),
            ),
            IconButton(
              tooltip: '선택 영구 삭제',
              icon: const Icon(Icons.delete_forever_outlined),
              onPressed: () => _deleteForever(_chosen, '영구 삭제'),
            ),
          ] else if (_docs.isNotEmpty)
            TextButton(
              onPressed: () => _deleteForever(_docs, '모두 비우기'),
              child: const Text('휴지통 비우기'),
            ),
        ],
      ),
      body: _docs.isEmpty
          ? const EmptyState(
              icon: Icons.delete_outline,
              message: '휴지통이 비어 있습니다.\n문서를 삭제하면 여기로 옮겨집니다.',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.screen,
                AppSpace.sm,
                AppSpace.screen,
                AppSpace.section,
              ),
              children: [
                Text(
                  _selecting
                      ? '복원하거나 영구 삭제할 문서를 고른 뒤 위의 버튼을 누르세요.'
                      : '문서를 길게 누르면 여러 개를 한꺼번에 고를 수 있어요.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                GroupCard(
                  children: [
                    for (final d in _docs)
                      _TrashRow(
                        doc: d,
                        selecting: _selecting,
                        selected: _selected.contains(d.id),
                        onTap: _selecting ? () => _toggle(d) : null,
                        onLongPress: () => _toggle(d),
                        onRestore: () => _restore([d]),
                        onDelete: () => _deleteForever([d], '영구 삭제'),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// [클래스] 휴지통의 문서 한 줄(PDF 아이콘 또는 선택 표시, 제목, 쪽수·삭제일, 복원/영구 삭제 버튼).
class _TrashRow extends StatelessWidget {
  const _TrashRow({
    required this.doc,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onRestore,
    required this.onDelete,
  });

  final PdfDoc doc;
  final bool selecting;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback onLongPress;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  /// [기능] 삭제일을 "YYYY.MM.DD 삭제"로 만들고, 선택 모드면 체크 아이콘을, 아니면 PDF 아이콘과
  ///      [복원]/[영구 삭제] 버튼을 붙인 ListTile을 그린다.
  /// [UI/UX] 휴지통 문서 한 줄. "12쪽 · 2026.12.08 삭제"처럼 보이고, 누르거나 길게 누르면 선택이 바뀐다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _TrashPageState.build()
  /// [이후] IconTile, 콜백 onTap/onLongPress(_TrashPageState._toggle()), onRestore(_restore()),
  ///      onDelete(_deleteForever())
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final when = doc.deletedAt;
    final date = when == null
        ? ''
        : '${when.year}.${when.month.toString().padLeft(2, '0')}.${when.day.toString().padLeft(2, '0')} 삭제';
    return ListTile(
      selected: selected,
      onTap: onTap,
      onLongPress: onLongPress,
      leading: selecting
          ? Icon(
              selected ? Icons.check_circle : Icons.radio_button_unchecked,
              color: selected ? cs.primary : cs.outline,
            )
          : const IconTile(Icons.picture_as_pdf_outlined),
      title: Text(
        doc.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleSmall,
      ),
      subtitle: Text(
        '${doc.pageCount}쪽${date.isEmpty ? '' : ' · $date'}',
        style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
      ),
      trailing: selecting
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '복원',
                  icon: const Icon(Icons.restore),
                  onPressed: onRestore,
                ),
                IconButton(
                  tooltip: '영구 삭제',
                  icon: const Icon(Icons.delete_forever_outlined),
                  onPressed: onDelete,
                ),
              ],
            ),
    );
  }
}
