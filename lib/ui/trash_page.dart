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

class _TrashPageState extends State<TrashPage> {
  late List<PdfDoc> _docs = widget.library.trashed();
  final _selected = <int>{};

  bool get _selecting => _selected.isNotEmpty;

  void _reload() {
    setState(() {
      _docs = widget.library.trashed();
      _selected.removeWhere((id) => !_docs.any((d) => d.id == id));
    });
  }

  void _toggle(PdfDoc doc) => setState(() {
    if (!_selected.remove(doc.id)) _selected.add(doc.id);
  });

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  List<PdfDoc> get _chosen => [
    for (final d in _docs)
      if (_selected.contains(d.id)) d,
  ];

  void _restore(List<PdfDoc> docs) {
    for (final d in docs) {
      widget.library.restore(d);
    }
    _selected.clear();
    _reload();
    _message('${docs.length}개 문서를 복원했습니다.');
  }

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
