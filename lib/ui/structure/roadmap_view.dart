import 'package:material_ui/material_ui.dart';

import '../../ai/structure.dart';
import '../theme.dart';
import 'structure_view.dart';

/// 이수 로드맵. 학기 순 타임라인에 과목과 이수 상태를 붙인다.
class RoadmapView extends StatelessWidget {
  const RoadmapView({super.key, required this.ctx});

  final NodeContext ctx;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final groups = ctx.structure.groups;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var g = 0; g < groups.length; g++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 22,
                  child: Column(
                    children: [
                      const SizedBox(height: 4),
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      if (g < groups.length - 1)
                        Expanded(
                          child: Container(
                            width: 2,
                            color: scheme.primary.withValues(alpha: 0.3),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          groups[g].$1,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final n in groups[g].$2)
                          CourseTile(node: n, ctx: ctx),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 과목 한 줄: 과목명, 상태 꼬리표, 한 줄 설명.
class CourseTile extends StatelessWidget {
  const CourseTile({super.key, required this.node, required this.ctx});

  final StructureNode node;
  final NodeContext ctx;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final study = StudyColors.from(context);
    final status = ctx.statusOf(node);
    final goal = status == NodeStatus.goal;
    final (Color bg, Color fg) = switch (status) {
      NodeStatus.done => (study.knownContainer, study.onKnownContainer),
      NodeStatus.todo => (study.unknownContainer, study.onUnknownContainer),
      NodeStatus.goal => (scheme.primary, scheme.onPrimary),
      NodeStatus.recommended || NodeStatus.none => (
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
    };
    final label = status == NodeStatus.none ? null : status.label;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: goal ? scheme.primaryContainer : scheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: goal ? scheme.primary : scheme.outlineVariant,
          width: goal ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => ctx.onTap(node),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      node.label,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (label != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          color: fg,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
              if (node.detail.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    node.detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
