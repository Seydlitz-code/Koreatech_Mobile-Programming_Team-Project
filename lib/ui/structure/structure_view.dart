// [파일] lib/ui/structure/structure_view.dart
// [역할] AI 결과 구조(KnowledgeStructure)를 종류(개념 지도·트리·흐름·로드맵·계획)에 맞는 화면으로 그린다.
//        제목·요약·근거 확인 표시·학습 조언, 이해도 범례, 공통 노드 블록(NodeChip)과 노드 상세 시트 열기를 맡는다.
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

  /// [기능] 노드 이름으로 저장된 이해도(알아요/모르겠어요/없음)를 돌려준다.
  /// [UI/UX] 블록을 이해도 색(초록·빨강·기본)으로 칠하는 데 쓰인다.
  /// [이전] NodeChip.build(), ConceptMapView의 노드 그리기
  /// [이후] AppStore.understanding()
  Understanding? understanding(StructureNode n) => store.understanding(n.label);

  /// 이수 상태. 사용자가 입력한 이수 내역이 LLM 판단보다 우선한다.
  /// [기능] 목표 노드는 그대로 두고, 이름이 같은 이수 내역이 있으면 하나라도 이수했을 때만 완료,
  ///        아니면 미완료로 돌려준다. 이수 내역이 없으면 LLM이 정한 상태를 쓴다.
  /// [UI/UX] 로드맵의 과목 칸에 이수 완료·미이수 표시가 실제 이수 내역대로 보이게 한다.
  /// [이전] CourseTile.build()
  /// [이후] AppDb.compact(), AppStore.courses()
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

/// [클래스] StructureView의 상태: 노드 상세 시트와 학습 조언 대화상자를 열고 닫힌 뒤 다시 그린다.
class _StructureViewState extends State<StructureView> {
  /// [기능] 노드의 근거 문서를 찾아 노드 상세 시트를 띄우고, 닫히면 다시 그려 이해도 색을 갱신한다.
  ///        확인된 인용만 뷰어 강조어로 넘긴다.
  /// [UI/UX] 블록을 누르면 아래에서 상세 시트가 올라오고, 닫으면 블록 색이 점검 결과대로 바뀐다.
  /// [이전] NodeContext.onTap(→ NodeChip, ConceptMapView, PlanView, CourseTile에서 블록을 누를 때)
  /// [이후] showModalBottomSheet(→ NodeSheet), widget.onOpenSource(→ AppShell._open())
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

  /// [기능] 학습 조언 글을 대화상자로 띄운다.
  /// [UI/UX] 전구 아이콘과 "학습 조언" 제목, 조언 본문, "닫기" 버튼이 있는 대화상자.
  /// [이전] 사용자가 개념 지도 머리의 "학습 조언" 칩을 누를 때(ActionChip.onPressed)
  /// [이후] showDialog(→ AlertDialog)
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

  /// [기능] NodeContext를 만들고 제목·요약·근거 확인 알약·학습 조언 머리를 만든 뒤, 개념 지도면 남은
  ///        높이를 다 쓰는 지도 화면을, 그 외 종류면 해당 하위 화면을 담은 스크롤 목록을 그린다.
  /// [UI/UX] 결과 화면 본문. 원문 근거 확인 수, 범례, 학습 조언 상자, "블록을 누르면…" 안내를 보여 준다.
  /// [이전] ResultPage의 viewBuilder(→ AppShell._pushResult()에서 StructureView 생성), setState 후 다시 그릴 때
  /// [이후] ConceptMapView, TreeView, FlowView, RoadmapView, PlanView, _Legend, _showAdvice(),
  ///        _showNode()(NodeContext.onTap으로 넘김)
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

  /// [기능] 알아요·모르겠어요·아직 안 봄 세 가지 색 견본과 이름을 한 줄로 늘어놓는다.
  /// [UI/UX] 블록 색이 무엇을 뜻하는지 알려 주는 범례.
  /// [이전] StructureView.build()(개념 지도, 트리·흐름 화면)
  /// [이후] 없음(위젯만 그린다)
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final study = StudyColors.from(context);

    /// [기능] 색 견본 상자(바탕·테두리·아이콘)와 이름 글자로 범례 항목 하나를 만든다.
    /// [UI/UX] 범례의 "■ 알아요" 같은 항목 하나.
    /// [이전] _Legend.build()
    /// [이후] 없음(위젯만 돌려준다)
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

  /// [기능] 노드의 이해도와 강조 여부로 바탕·글자·테두리 색과 표시 아이콘을 정해 둥근 블록을 그린다.
  /// [UI/UX] 개념 이름이 적힌 블록. 알아요면 초록, 모르겠어요면 빨강, 누르면 노드 상세 시트가 열린다.
  /// [이전] TreeView._branch(), FlowView.build(), ConceptMapView.build()에서 NodeChip 생성 시
  /// [이후] NodeContext.understanding(), NodeContext.onTap(→ _StructureViewState._showNode())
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
