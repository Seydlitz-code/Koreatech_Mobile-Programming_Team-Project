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
  final void Function(String question) onAsk;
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

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _submit() {
    final q = _query.text.trim();
    if (q.isEmpty) return;
    widget.onAsk(q);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '무엇이 궁금한가요?',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              tooltip: '설정',
              icon: const Icon(Icons.settings_outlined),
              onPressed: widget.onOpenSettings,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '자료에서 찾은 내용을 개념 지도, 로드맵, 흐름도처럼 질문에 맞는 모양으로 보여 드려요.',
          style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _query,
          minLines: 1,
          maxLines: 4,
          textInputAction: TextInputAction.send,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            hintText: '질문을 입력하세요',
            filled: true,
            fillColor: scheme.surfaceContainerHighest,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            suffixIcon: IconButton(
              tooltip: '질문하기',
              icon: const Icon(Icons.send),
              onPressed: _query.text.trim().isEmpty ? null : _submit,
            ),
          ),
        ),
        const SizedBox(height: 16),
        const SectionTitle('자주 하는 질문'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final q in AskTab.examples)
              ActionChip(
                label: Text(q),
                onPressed: () => setState(() {
                  _query.text = q;
                  _query.selection = TextSelection.collapsed(offset: q.length);
                }),
              ),
          ],
        ),
        const SizedBox(height: 24),
        const SectionTitle('내 자료함'),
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
          Card(
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final d in widget.docs.take(3))
                  ListTile(
                    leading: const Icon(Icons.picture_as_pdf_outlined),
                    title: Text(
                      d.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      d.isIndexed ? '${d.pageCount}쪽 · 색인 완료' : '색인 미완료',
                    ),
                  ),
                if (widget.docs.length > 3)
                  ListTile(
                    title: Text('외 ${widget.docs.length - 3}개 전체 보기'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: widget.onOpenDocs,
                  ),
              ],
            ),
          ),
        if (widget.recent.isNotEmpty) ...[
          const SizedBox(height: 24),
          const SectionTitle('최근 만든 지도'),
          for (final m in widget.recent)
            Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(kindIcon(m.structure.kind)),
                title: Text(
                  m.structure.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  m.question,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  m.structure.kind.label,
                  style: TextStyle(color: scheme.primary, fontSize: 12),
                ),
                onTap: () => widget.onOpenMap(m),
              ),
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
