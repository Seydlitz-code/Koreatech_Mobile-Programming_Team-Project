import 'package:material_ui/material_ui.dart';

import '../../ai/structure.dart';
import 'structure_view.dart';

/// 문제 → 원인 → 해결 트리. 깊이마다 들여 쓰고 왼쪽 선으로 잇는다.
class TreeView extends StatelessWidget {
  const TreeView({super.key, required this.ctx});

  final NodeContext ctx;

  @override
  Widget build(BuildContext context) {
    final roots = ctx.structure.childrenOf(null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final r in roots) _branch(context, r, 0, {})],
    );
  }

  Widget _branch(
    BuildContext context,
    StructureNode n,
    int depth,
    Set<String> seen,
  ) {
    final scheme = Theme.of(context).colorScheme;
    // 순환 참조 방어
    final path = {...seen, n.id};
    final kids = ctx.structure
        .childrenOf(n.id)
        .where((c) => !path.contains(c.id))
        .toList();
    final tag = switch (n.role) {
      NodeRole.problem => '문제',
      NodeRole.cause => '원인',
      NodeRole.solution => '해결',
      _ => null,
    };
    return Padding(
      padding: EdgeInsets.only(top: depth == 0 ? 0 : 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (tag != null)
                Container(
                  width: 40,
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  decoration: BoxDecoration(
                    color: switch (n.role) {
                      NodeRole.problem => scheme.errorContainer,
                      NodeRole.solution => scheme.tertiaryContainer,
                      _ => scheme.secondaryContainer,
                    },
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    tag,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              Expanded(
                child: NodeChip(
                  node: n,
                  ctx: ctx,
                  emphasis: n.role == NodeRole.problem,
                ),
              ),
            ],
          ),
          if (kids.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(left: 19, top: 4),
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: scheme.outlineVariant, width: 2),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final k in kids) _branch(context, k, depth + 1, path),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
