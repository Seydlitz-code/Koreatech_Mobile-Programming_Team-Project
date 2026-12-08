// [파일] lib/ui/structure/tree_view.dart
// [역할] AI가 만든 결과 구조 중 '트리(tree)' 종류를 문제 → 원인 → 해결 트리로 그리는 화면 조각.
//        깊이마다 들여 쓰고 왼쪽 세로선으로 부모·자식을 잇는다.
import 'package:material_ui/material_ui.dart';

import '../../ai/structure.dart';
import 'structure_view.dart';

/// 문제 → 원인 → 해결 트리. 깊이마다 들여 쓰고 왼쪽 선으로 잇는다.
class TreeView extends StatelessWidget {
  const TreeView({super.key, required this.ctx});

  /// [기능] 구조·저장소·블록 탭 콜백을 묶은 공통 문맥.
  final NodeContext ctx;

  /// [기능] 부모가 없는 뿌리 노드들(childrenOf(null))을 찾아 각각 _branch()로 서브트리를 그려
  ///        세로로 쌓은 Column을 돌려준다.
  /// [UI/UX] 문제·원인·해결 꼬리표가 붙은 블록들이 들여쓰기된 트리 형태로 보인다.
  /// [이전] Flutter 프레임워크(위젯 생성 시) ← _StructureViewState.build()가 StructureKind.tree일 때 생성
  /// [이후] KnowledgeStructure.childrenOf(), _branch()
  @override
  Widget build(BuildContext context) {
    final roots = ctx.structure.childrenOf(null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final r in roots) _branch(context, r, 0, {})],
    );
  }

  /// [기능] 노드 n 하나와 그 자식들을 재귀로 그린다. 역할(문제/원인/해결)에 맞는 꼬리표를 붙이고,
  ///        지나온 경로(seen)에 이미 있는 자식은 빼서 순환 참조로 무한 반복되지 않게 한다.
  /// [UI/UX] 역할 색 꼬리표 + 블록 한 줄, 그 아래 왼쪽 세로선과 함께 들여 쓴 하위 블록들을 보여 준다.
  ///        '문제' 블록은 강조되고, 블록을 누르면 근거 시트가 열린다.
  /// [이전] TreeView.build(), _branch()(자기 자신 재귀 호출)
  /// [이후] KnowledgeStructure.childrenOf(), NodeChip, _branch()(자식마다 재귀)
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
