import 'package:material_ui/material_ui.dart';

import '../../ai/structure.dart';
import '../../db.dart';
import '../../library.dart';
import '../../store.dart';
import '../common.dart';
import '../theme.dart';
import 'concept_map_view.dart';
import 'flow_view.dart';
import 'node_sheet.dart';
import 'plan_view.dart';
import 'roadmap_view.dart';
import 'tree_view.dart';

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
    // 같은 과목을 재수강했으면 하나라도 이수(P 등)한 기록이 있어야 완료다.
    // F, NP, 수강 중은 이수 완료가 아니다.
    final mine = [
      for (final c in store.courses())
        if (AppDb.compact(c.name) == key) c,
    ];
    if (mine.isEmpty) return n.status;
    return mine.any((c) => c.passed) ? NodeStatus.done : NodeStatus.todo;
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

  void _showAdvice(String advice) => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.lightbulb_outline),
      title: const Text('학습 조언'),
      content: Text(advice),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('닫기')),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = widget.structure;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ctx = NodeContext(
      structure: s,
      store: widget.store,
      onTap: _showNode,
    );
    final isMap = s.kind == StructureKind.conceptMap;
    final self = s.kind == StructureKind.tree || s.kind == StructureKind.flow;
    final check = s.quoteCheck;
    final header = [
      Text(s.title, style: theme.textTheme.titleLarge),
      if (s.summary.isNotEmpty) ...[
        const SizedBox(height: AppSpace.xs),
        Text(
          s.summary,
          maxLines: isMap ? 2 : null,
          overflow: isMap ? TextOverflow.ellipsis : null,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
      if (check.total > 0 || (isMap && s.advice != null)) ...[
        const SizedBox(height: AppSpace.sm),
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (check.total > 0)
              Tooltip(
                message: check.verified == check.total
                    ? '모든 블록의 인용을 원문에서 찾았어요'
                    : '나머지는 블록 설명에 “근거 미확인”으로 표시돼요',
                child: StatusPill(
                  '원문 근거 확인 ${check.verified} / ${check.total}',
                  tone: check.verified == check.total
                      ? PillTone.known
                      : PillTone.warn,
                  icon: check.verified == check.total
                      ? Icons.verified_outlined
                      : Icons.report_outlined,
                ),
              ),
            if (isMap && s.advice != null)
              ActionChip(
                avatar: Icon(
                  Icons.lightbulb_outline,
                  size: 16,
                  color: cs.onTertiaryContainer,
                ),
                backgroundColor: cs.tertiaryContainer,
                labelStyle: theme.textTheme.labelMedium?.copyWith(
                  color: cs.onTertiaryContainer,
                ),
                visualDensity: VisualDensity.compact,
                label: const Text('학습 조언'),
                onPressed: () => _showAdvice(s.advice!),
              ),
          ],
        ),
      ],
    ];
    if (isMap) {
      // 지도는 남은 높이를 모두 쓰고 그 안에서 옮기고 확대한다.
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.screen,
          AppSpace.sm,
          AppSpace.screen,
          AppSpace.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...header,
            const SizedBox(height: AppSpace.md),
            Expanded(child: ConceptMapView(ctx: ctx)),
            const SizedBox(height: AppSpace.sm),
            const _Legend(),
            const SizedBox(height: 2),
            Text(
              '블록을 누르면 근거를, + 를 누르면 하위 개념을 볼 수 있어요.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.sm,
        AppSpace.screen,
        AppSpace.section,
      ),
      children: [
        ...header,
        const SizedBox(height: AppSpace.lg),
        switch (s.kind) {
          StructureKind.conceptMap => const SizedBox.shrink(), // 위에서 따로 그린다
          StructureKind.tree => TreeView(ctx: ctx),
          StructureKind.flow => FlowView(ctx: ctx),
          StructureKind.roadmap => RoadmapView(ctx: ctx),
          StructureKind.plan => PlanView(ctx: ctx),
        },
        if (self) ...[const SizedBox(height: AppSpace.md), const _Legend()],
        if (s.advice != null) ...[
          const SizedBox(height: AppSpace.lg),
          Container(
            padding: const EdgeInsets.all(AppSpace.lg),
            decoration: BoxDecoration(
              color: cs.tertiaryContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lightbulb_outline, color: cs.onTertiaryContainer),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Text(
                    s.advice!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onTertiaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpace.md),
        Text(
          '블록을 누르면 설명과 원문 근거를 볼 수 있어요.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// 이해도 범례 한 줄.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final study = StudyColors.from(context);
    Widget item(Color bg, Color border, IconData? icon, Color fg, String t) =>
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: border),
              ),
              child: icon == null ? null : Icon(icon, size: 11, color: fg),
            ),
            const SizedBox(width: 6),
            Text(t, style: theme.textTheme.bodySmall),
          ],
        );
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        item(
          study.knownContainer,
          study.known,
          Icons.check,
          study.known,
          '알아요',
        ),
        item(
          study.unknownContainer,
          study.unknown,
          Icons.priority_high,
          study.unknown,
          '모르겠어요',
        ),
        item(
          cs.surfaceContainerLowest,
          cs.outlineVariant,
          null,
          cs.onSurface,
          '아직 안 봄',
        ),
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
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final study = StudyColors.from(context);
    final u = ctx.understanding(node);
    final (Color bg, Color fg, Color border) = switch (u) {
      Understanding.known => (
        study.knownContainer,
        study.onKnownContainer,
        study.known,
      ),
      Understanding.unknown => (
        study.unknownContainer,
        study.onUnknownContainer,
        study.unknown,
      ),
      null when emphasis => (cs.primary, cs.onPrimary, cs.primary),
      null => (cs.surfaceContainerLowest, cs.onSurface, cs.outlineVariant),
    };
    final mark = switch (u) {
      Understanding.known => Icons.check_circle,
      Understanding.unknown => Icons.help,
      null => null,
    };
    return SizedBox(
      width: width,
      child: Material(
        color: bg,
        elevation: 1,
        shadowColor: cs.shadow.withValues(alpha: 0.25),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: border,
            width: u != null || emphasis ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => ctx.onTap(node),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    node.label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: fg,
                      fontSize: 13,
                      height: 1.25,
                      fontWeight: emphasis ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (mark != null)
                Positioned(
                  top: 3,
                  right: 3,
                  child: Icon(mark, size: 13, color: border),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
