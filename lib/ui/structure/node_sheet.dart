import 'package:material_ui/material_ui.dart';

import '../../ai/structure.dart';
import '../../library.dart';
import '../../store.dart';
import 'structure_view.dart';

/// 노드 상세: 쉬운 설명, 원문 근거, 자기 점검.
class NodeSheet extends StatefulWidget {
  const NodeSheet({
    super.key,
    required this.node,
    required this.structure,
    required this.sourceDoc,
    required this.store,
    required this.onOpenSource,
    required this.onAsk,
  });

  final StructureNode node;
  final KnowledgeStructure structure;
  final PdfDoc? sourceDoc;
  final AppStore store;
  final VoidCallback? onOpenSource;
  final void Function(String question) onAsk;

  @override
  State<NodeSheet> createState() => _NodeSheetState();
}

class _NodeSheetState extends State<NodeSheet> {
  late Understanding? _u = widget.store.understanding(widget.node.label);

  void _mark(Understanding u) {
    final next = _u == u ? null : u; // 같은 버튼을 다시 누르면 표시 해제
    widget.store.setUnderstanding(
      widget.node.label,
      next,
      docId: widget.node.sourceDocId,
      page: widget.node.sourcePage,
    );
    setState(() => _u = next);
  }

  String? get _relation {
    final n = widget.node;
    final parent = n.parentId == null
        ? null
        : widget.structure.byId(n.parentId!);
    return switch (n.role) {
      NodeRole.center => '중심 개념',
      NodeRole.parent => '상위 개념',
      NodeRole.sibling => '같은 수준의 개념',
      NodeRole.child when parent != null => '${parent.label}의 하위 개념',
      NodeRole.problem => '문제',
      NodeRole.cause => '원인',
      NodeRole.solution when parent != null => '${parent.label}의 해결 방법',
      NodeRole.step => '${n.order + 1}단계',
      NodeRole.course || NodeRole.retake => [
        n.group,
        n.status.label,
      ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.node;
    final scheme = Theme.of(context).colorScheme;
    final rel = _relation;
    final canCheck = widget.structure.kind != StructureKind.plan;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              n.label,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            if (rel != null && rel.isNotEmpty)
              Text(rel, style: TextStyle(color: scheme.onSurfaceVariant)),
            if (n.detail.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Text(
                '쉽게 말하면',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(n.detail, style: const TextStyle(height: 1.5)),
            ],
            if (n.quote != null || widget.sourceDoc != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  border: Border(
                    left: BorderSide(color: scheme.primary, width: 3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (n.quote != null)
                      Text('“${n.quote}”', style: const TextStyle(height: 1.5)),
                    if (n.quote != null && n.quoteVerified != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: _VerifyBadge(verified: n.quoteVerified!),
                      ),
                    if (widget.sourceDoc != null && n.sourcePage != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '근거: ${widget.sourceDoc!.title} ${n.sourcePage}쪽',
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ] else ...[
              const SizedBox(height: 14),
              Text(
                '이 블록은 자료에서 직접 찾은 근거가 없습니다.',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: widget.onOpenSource == null
                        ? null
                        : () {
                            Navigator.pop(context);
                            widget.onOpenSource!();
                          },
                    icon: const Icon(Icons.menu_book_outlined),
                    label: const Text('원문 보기'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onAsk('${n.label}이(가) 이해가 안 돼');
                    },
                    icon: const Icon(Icons.hub_outlined),
                    label: const Text('이 개념으로 지도'),
                  ),
                ),
              ],
            ),
            if (canCheck) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _CheckButton(
                      label: '알아요',
                      color: knownColor,
                      selected: _u == Understanding.known,
                      onTap: () => _mark(Understanding.known),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _CheckButton(
                      label: '모르겠어요',
                      color: unknownColor,
                      selected: _u == Understanding.unknown,
                      onTap: () => _mark(Understanding.unknown),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 인용문이 원문에 실제로 있는지 앱이 확인한 결과.
class _VerifyBadge extends StatelessWidget {
  const _VerifyBadge({required this.verified});

  final bool verified;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = verified ? knownColor : scheme.error;
    return Row(
      children: [
        Icon(
          verified ? Icons.verified_outlined : Icons.report_outlined,
          size: 16,
          color: color,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            verified ? '원문에서 이 구절을 확인했습니다' : '근거 미확인: 원문에서 이 구절을 찾지 못했습니다',
            style: TextStyle(color: color, fontSize: 13),
          ),
        ),
      ],
    );
  }
}

class _CheckButton extends StatelessWidget {
  const _CheckButton({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? color : color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 13),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (selected) ...[
                const Icon(Icons.check, size: 18, color: Colors.white),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: selected ? Colors.white : color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
