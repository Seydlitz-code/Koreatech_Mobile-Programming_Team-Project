// [파일] lib/ui/structure/flow_view.dart
// [역할] AI가 만든 결과 구조 중 '흐름(flow)' 종류를 단계 흐름도로 그리는 화면 조각.
//        번호 원·세로 화살표로 순서를 잇고, 각 단계 블록(NodeChip)과 설명을 옆에 둔다.
import 'package:material_ui/material_ui.dart';

import 'structure_view.dart';

/// 단계 흐름도. 번호 원과 화살표로 순서를 보여 주고 옆에 설명을 둔다.
class FlowView extends StatelessWidget {
  const FlowView({super.key, required this.ctx});

  /// [기능] 구조·저장소·블록 탭 콜백을 묶은 공통 문맥.
  final NodeContext ctx;

  /// [기능] ctx.structure.ordered로 순서대로 정렬된 단계를 받아, 단계마다 번호 원·연결선·블록·설명을
  ///        한 줄씩 Column으로 쌓아 돌려준다.
  /// [UI/UX] 1, 2, 3… 번호 원이 세로선과 화살표로 이어진 흐름도를 보여 주고, 블록을 누르면
  ///        근거 시트(NodeSheet)가 열린다(NodeChip → ctx.onTap).
  /// [이전] Flutter 프레임워크(위젯 생성 시) ← _StructureViewState.build()가 StructureKind.flow일 때 생성
  /// [이후] KnowledgeStructure.ordered, NodeChip(블록 그리기)
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final steps = ctx.structure.ordered;
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 36,
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: scheme.primary,
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            color: scheme.onPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (i < steps.length - 1)
                        Expanded(
                          child: Container(
                            width: 2,
                            color: scheme.outlineVariant,
                          ),
                        ),
                      if (i < steps.length - 1)
                        Icon(
                          Icons.arrow_drop_down,
                          size: 18,
                          color: scheme.outline,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        NodeChip(node: steps[i], ctx: ctx),
                        if (steps[i].detail.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6, left: 4),
                            child: Text(
                              steps[i].detail,
                              style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: 13,
                                height: 1.45,
                              ),
                            ),
                          ),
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
