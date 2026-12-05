import 'package:material_ui/material_ui.dart';

import '../../ai/structure.dart';
import '../../db.dart';
import '../../library.dart';
import '../../store.dart';
import 'concept_map_view.dart';
import 'flow_view.dart';
import 'node_sheet.dart';
import 'plan_view.dart';
import 'roadmap_view.dart';
import 'tree_view.dart';

const knownColor = Color(0xFF12A46B);
const unknownColor = Color(0xFFE5484D);

/// 노드를 그리는 하위 화면이 공통으로 쓰는 것.
class NodeContext {
  const NodeContext({
    required this.structure,
    required this.store,
    required this.onTap,
  });

  final KnowledgeStructure structure;
  final AppStore store;
  final Future<void> Function(StructureNode) onTap;

  Understanding? understanding(StructureNode n) => store.understanding(n.label);

  /// 이수 상태. 사용자가 입력한 이수 내역이 LLM 판단보다 우선한다.
  NodeStatus statusOf(StructureNode n) {
    if (n.status == NodeStatus.goal) return NodeStatus.goal;
    final key = AppDb.compact(n.label);
    for (final c in store.courses()) {
      if (AppDb.compact(c.name) != key) continue;
      return c.grade.startsWith('F') ? NodeStatus.todo : NodeStatus.done;
    }
    return n.status;
  }
}

/// 결과 구조 하나를 종류에 맞는 화면으로 그린다.
class StructureView extends StatefulWidget {
  const StructureView({
    super.key,
    required this.structure,
    required this.docs,
    required this.store,
    required this.onOpenSource,
    required this.onAsk,
  });

  final KnowledgeStructure structure;
  final List<PdfDoc> docs;
  final AppStore store;
  final void Function(PdfDoc doc, int page, String? quote) onOpenSource;
  final void Function(String question) onAsk;

  @override
  State<StructureView> createState() => _StructureViewState();
}

class _StructureViewState extends State<StructureView> {
  Future<void> _showNode(StructureNode node) async {
    final doc = widget.docs.where((d) => d.id == node.sourceDocId).firstOrNull;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => NodeSheet(
        node: node,
        structure: widget.structure,
        sourceDoc: doc,
        store: widget.store,
        onOpenSource: doc == null || node.sourcePage == null
            ? null
            // 확인된 인용만 뷰어에서 강조한다(없는 구절은 찾을 수 없다).
            : () => widget.onOpenSource(
                doc,
                node.sourcePage!,
                node.quoteVerified == true ? node.quote : null,
              ),
        onAsk: widget.onAsk,
      ),
    );
    if (mounted) setState(() {}); // 자기 점검 색 갱신
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.structure;
    final scheme = Theme.of(context).colorScheme;
    final ctx = NodeContext(
      structure: s,
      store: widget.store,
      onTap: _showNode,
    );
    final self = s.kind == StructureKind.tree || s.kind == StructureKind.flow;
    final header = [
      Text(
        s.title,
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
      ),
      if (s.summary.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(
          s.summary,
          maxLines: s.kind == StructureKind.conceptMap ? 3 : null,
          overflow: s.kind == StructureKind.conceptMap
              ? TextOverflow.ellipsis
              : null,
          style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
        ),
      ],
      if (s.quoteCheck.total > 0) ...[
        const SizedBox(height: 8),
        _QuoteCheck(s.quoteCheck.verified, s.quoteCheck.total),
      ],
    ];
    if (s.kind == StructureKind.conceptMap) {
      // 지도는 남은 높이를 모두 쓰고 그 안에서 옮기고 확대한다.
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...header,
            const SizedBox(height: 12),
            Expanded(child: ConceptMapView(ctx: ctx)),
            const SizedBox(height: 10),
            Row(
              children: [
                const Expanded(child: _Legend()),
                if (s.advice != null)
                  TextButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('학습 조언'),
                        content: Text(s.advice!),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c),
                            child: const Text('닫기'),
                          ),
                        ],
                      ),
                    ),
                    icon: const Icon(Icons.lightbulb_outline, size: 18),
                    label: const Text('학습 조언'),
                  ),
              ],
            ),
            Text(
              '블록을 누르면 근거를, + 를 누르면 하위 개념을 볼 수 있어요. 두 손가락으로 확대해요.',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        ...header,
        const SizedBox(height: 16),
        switch (s.kind) {
          StructureKind.conceptMap => const SizedBox.shrink(), // 위에서 따로 그린다
          StructureKind.tree => TreeView(ctx: ctx),
          StructureKind.flow => FlowView(ctx: ctx),
          StructureKind.roadmap => RoadmapView(ctx: ctx),
          StructureKind.plan => PlanView(ctx: ctx),
        },
        if (self) ...[const SizedBox(height: 12), const _Legend()],
        if (s.advice != null) ...[
          const SizedBox(height: 16),
          Card(
            elevation: 0,
            color: scheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.lightbulb_outline,
                    color: scheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.advice!,
                      style: TextStyle(
                        color: scheme.onPrimaryContainer,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          '블록을 누르면 설명과 원문 근거를 볼 수 있어요.',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        ),
      ],
    );
  }
}

/// 원문 근거 검증 결과 한 줄. 일반 RAG와 달리 환각을 숫자로 보여 준다.
class _QuoteCheck extends StatelessWidget {
  const _QuoteCheck(this.verified, this.total);

  final int verified;
  final int total;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final all = verified == total;
    final color = all ? knownColor : scheme.error;
    return Row(
      children: [
        Icon(
          all ? Icons.verified_outlined : Icons.report_outlined,
          size: 18,
          color: color,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '원문 근거 확인 $verified / $total'
            '${all ? '' : ' · 나머지는 블록 설명에 “근거 미확인”으로 표시'}',
            style: TextStyle(color: color, fontSize: 13),
          ),
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget item(Color c, String t, {bool outline = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: c,
            borderRadius: BorderRadius.circular(3),
            border: outline ? Border.all(color: scheme.outline) : null,
          ),
        ),
        const SizedBox(width: 5),
        Text(t, style: const TextStyle(fontSize: 13)),
      ],
    );
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        item(knownColor, '알아요'),
        item(unknownColor, '모르겠어요'),
        item(scheme.surface, '아직 안 봄', outline: true),
      ],
    );
  }
}

/// 노드 블록 하나. 개념 계열은 이해도 색, 강조 노드는 primary 색.
class NodeChip extends StatelessWidget {
  const NodeChip({
    super.key,
    required this.node,
    required this.ctx,
    this.emphasis = false,
    this.width,
  });

  final StructureNode node;
  final NodeContext ctx;
  final bool emphasis;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final u = ctx.understanding(node);
    final (Color bg, Color fg) = switch (u) {
      Understanding.known => (knownColor, Colors.white),
      Understanding.unknown => (unknownColor, Colors.white),
      null when emphasis => (scheme.primary, scheme.onPrimary),
      null => (scheme.surfaceContainerLowest, scheme.onSurface),
    };
    return SizedBox(
      width: width,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: u == null && !emphasis
              ? BorderSide(color: scheme.outlineVariant)
              : (emphasis
                    ? BorderSide(color: scheme.primary, width: 2)
                    : BorderSide.none),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => ctx.onTap(node),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Text(
              node.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: emphasis ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
