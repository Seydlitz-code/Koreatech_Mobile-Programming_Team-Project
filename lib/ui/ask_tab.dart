import 'package:material_ui/material_ui.dart';

import '../ai/structure.dart';
import '../library.dart';
import '../store.dart';
import 'common.dart';

/// 홈 탭: 질문 입력, 자주 하는 질문, 자료함 요약, 최근 만든 지도.
class AskTab extends StatefulWidget {
  const AskTab({
    super.key,
    required this.docs,
    required this.recent,
    required this.onAsk,
    required this.onOpenMap,
    required this.onOpenSettings,
    required this.onOpenDocs,
  });

  final List<PdfDoc> docs;
  final List<SavedMap> recent;
  final void Function(String question, Set<int> docIds) onAsk;
  final void Function(SavedMap map) onOpenMap;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenDocs;

  /// 팀이 정한 대표 질문. 누르면 입력창에 들어간다.
  static const examples = [
    '2021학번 정보통신인데 모바일 프로그래밍 들으려면 선수과목 있어?',
    '경사하강법이 이해가 안 돼',
    '액티비티 생명주기 순서가 헷갈려',
    '졸업까지 남은 학기에 뭘 들어야 해?',
  ];

  @override
  State<AskTab> createState() => _AskTabState();
}

class _AskTabState extends State<AskTab> {
  final _query = TextEditingController();
  Set<int>? _selectedDocIds;

  List<PdfDoc> get _availableDocs =>
      widget.docs.where((d) => d.indexedPages > 0).toList();

  Set<int> get _effectiveDocIds => {
    for (final d in _availableDocs)
      if (_selectedDocIds == null || _selectedDocIds!.contains(d.id)) d.id,
  };

  Future<void> _selectDocs() async {
    final docs = _availableDocs;
    final selected = _effectiveDocIds;

    final result = await showDialog<Set<int>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('검색할 자료 선택'),
          content: SizedBox(
            width: 420,
            height: 360,
            child: Column(
              children: [
                CheckboxListTile(
                  title: const Text('전체 선택'),
                  value: selected.length == docs.length,
                  onChanged: (value) => update(() {
                    selected.clear();
                    if (value == true) {
                      selected.addAll(docs.map((d) => d.id));
                    }
                  }),
                ),
                const Divider(),
                Expanded(
                  child: ListView(
                    children: [
                      for (final doc in docs)
                        CheckboxListTile(
                          title: Text(doc.title),
                          value: selected.contains(doc.id),
                          onChanged: (value) => update(() {
                            if (value == true) {
                              selected.add(doc.id);
                            } else {
                              selected.remove(doc.id);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(context, selected),
              child: Text('${selected.length}개 적용'),
            ),
          ],
        ),
      ),
    );

    if (!mounted || result == null) return;
    setState(() {
      _selectedDocIds = result.length == docs.length ? null : result;
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _submit() {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    widget.onAsk(q, _effectiveDocIds);
  }

  void _pick(String q) => setState(() {
    _query.text = q;
    _query.selection = TextSelection.collapsed(offset: q.length);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ready = _effectiveDocIds.length;
    final canSend = _query.text.trim().isNotEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.sm,
        AppSpace.screen,
        AppSpace.section,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text('무엇이 궁금한가요?', style: theme.textTheme.headlineMedium),
            ),
            IconButton(
              tooltip: '설정',
              icon: const Icon(Icons.settings_outlined),
              onPressed: widget.onOpenSettings,
            ),
          ],
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          '자료에서 찾은 내용을 개념 지도, 로드맵, 흐름도처럼 질문에 맞는 모양으로 보여 드려요.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        // 작성 카드: 이 화면의 주인공.
        Container(
          padding: const EdgeInsets.fromLTRB(4, 4, 10, 10),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: cs.primary, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: cs.primary.withValues(alpha: 0.10),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _query,
                minLines: 2,
                maxLines: 5,
                textInputAction: TextInputAction.send,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
                style: theme.textTheme.bodyLarge,
                decoration: const InputDecoration(
                  hintText: '예) 경사하강법에서 학습률이 왜 중요해?',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
              Row(
                children: [
                  const SizedBox(width: 10),
                  TextButton.icon(
                    onPressed: _availableDocs.isEmpty ? null : _selectDocs,
                    icon: const Icon(Icons.description_outlined),
                    label: Text(
                      _availableDocs.isEmpty ? '등록된 자료 없음' : '자료 $ready개에서 찾기',
                    ),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: 44,
                    height: 44,
                    child: IconButton.filled(
                      tooltip: '질문하기',
                      icon: const Icon(Icons.arrow_upward),
                      onPressed: canSend ? _submit : null,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.xxl),
        const SectionTitle('자주 하는 질문'),
        SizedBox(
          height: 116,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: AskTab.examples.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpace.sm),
            itemBuilder: (_, i) {
              final q = AskTab.examples[i];
              return SizedBox(
                width: 176,
                child: Material(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _pick(q),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpace.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.chat_bubble_outline,
                            size: 18,
                            color: cs.primary,
                          ),
                          const SizedBox(height: 6),
                          Expanded(
                            child: Text(
                              q,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: AppSpace.xxl),
        SectionTitle(
          '내 자료함',
          trailing: widget.docs.isEmpty
              ? null
              : TextButton(
                  onPressed: widget.onOpenDocs,
                  child: Text('전체 ${widget.docs.length}개'),
                ),
        ),
        if (widget.docs.isEmpty)
          EmptyState(
            icon: Icons.picture_as_pdf_outlined,
            message: '아직 등록된 자료가 없습니다.\n강의자료나 대학요람 PDF를 추가해 주세요.',
            action: FilledButton.icon(
              onPressed: widget.onOpenDocs,
              icon: const Icon(Icons.add),
              label: const Text('자료 추가하러 가기'),
            ),
          )
        else
          GroupCard(
            children: [
              for (final d in widget.docs.take(3))
                ListTile(
                  leading: const IconTile(Icons.picture_as_pdf_outlined),
                  title: Text(
                    d.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  subtitle: Text(
                    d.isIndexed ? '${d.pageCount}쪽 · 색인 완료' : '색인 미완료',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  trailing: d.isIndexed
                      ? null
                      : const StatusPill('이어서 색인', tone: PillTone.warn),
                  onTap: widget.onOpenDocs,
                ),
              if (widget.docs.length > 3)
                ListTile(
                  title: Text('외 ${widget.docs.length - 3}개 전체 보기'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: widget.onOpenDocs,
                ),
            ],
          ),
        if (widget.recent.isNotEmpty) ...[
          const SizedBox(height: AppSpace.xxl),
          const SectionTitle('최근 만든 지도'),
          GroupCard(
            children: [
              for (final m in widget.recent)
                ListTile(
                  leading: IconTile(kindIcon(m.structure.kind)),
                  title: Text(
                    m.structure.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  subtitle: Text(
                    m.question,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  trailing: StatusPill(m.structure.kind.label),
                  onTap: () => widget.onOpenMap(m),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

IconData kindIcon(StructureKind k) => switch (k) {
  StructureKind.conceptMap => Icons.hub_outlined,
  StructureKind.tree => Icons.account_tree_outlined,
  StructureKind.flow => Icons.linear_scale,
  StructureKind.roadmap => Icons.route_outlined,
  StructureKind.plan => Icons.calendar_month_outlined,
};
