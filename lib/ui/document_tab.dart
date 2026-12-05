import 'package:material_ui/material_ui.dart';

import '../library.dart';
import 'common.dart';

/// 자료함 탭: 등록된 PDF 목록, 색인 상태, 추가·삭제.
class DocumentTab extends StatelessWidget {
  const DocumentTab({
    super.key,
    required this.docs,
    required this.job,
    required this.onAdd,
    required this.onOpen,
    required this.onResume,
    required this.onRemove,
  });

  final List<PdfDoc> docs;
  final IndexJob? job;

  /// 색인 중이면 null(버튼 비활성).
  final VoidCallback? onAdd;
  final void Function(PdfDoc doc) onOpen;
  final void Function(PdfDoc doc) onResume;
  final void Function(PdfDoc doc) onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final busy = job != null;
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
            child: IndexProgress(job: job!),
          ),
        if (docs.isEmpty)
          EmptyState(
            icon: Icons.folder_open,
            message: '등록된 문서가 없습니다.\nPDF를 추가하면 내용으로 검색할 수 있어요.',
            action: FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('PDF 추가'),
            ),
          )
        else ...[
          SectionTitle('등록된 자료 ${docs.length}개'),
          GroupCard(
            children: [
              for (final doc in docs)
                ListTile(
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
                  subtitle: doc.isIndexed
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
                      ? () => onOpen(doc)
                      : (busy ? null : () => onResume(doc)),
                  trailing: IconButton(
                    tooltip: '삭제',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: busy ? null : () => onRemove(doc),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
    if (docs.isEmpty) return list;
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
}
