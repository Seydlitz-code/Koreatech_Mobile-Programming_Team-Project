// [파일] lib/ui/structure/roadmap_view.dart
// [역할] AI가 만든 결과 구조 중 '이수 로드맵(roadmap)' 종류를 학기 순 세로 타임라인으로 그리는 화면 조각.
//        과목 한 줄 카드(CourseTile)도 여기 있으며 졸업 수강 계획(PlanView)도 함께 쓴다.
import 'package:material_ui/material_ui.dart';

import '../../ai/structure.dart';
import '../theme.dart';
import 'structure_view.dart';

/// 이수 로드맵. 학기 순 타임라인에 과목과 이수 상태를 붙인다.
class RoadmapView extends StatelessWidget {
  const RoadmapView({super.key, required this.ctx});

  /// [기능] 구조·저장소·블록 탭 콜백을 묶은 공통 문맥.
  final NodeContext ctx;

  /// [기능] ctx.structure.groups(학기 이름, 과목 노드 목록)를 받아 학기마다 점·세로선과
  ///        학기 이름, 과목 카드들을 한 덩어리로 그려 세로로 쌓는다.
  /// [UI/UX] 학기 순 타임라인이 보이고, 각 학기 아래 과목 카드에 이수 상태 꼬리표가 붙는다.
  ///        과목을 누르면 근거 시트(NodeSheet)가 열린다.
  /// [이전] Flutter 프레임워크(위젯 생성 시) ← _StructureViewState.build()가 StructureKind.roadmap일 때 생성
  /// [이후] KnowledgeStructure.groups, CourseTile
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

  /// [기능] 이 줄에 그릴 과목 노드.
  final StructureNode node;

  /// [기능] 구조·저장소·블록 탭 콜백을 묶은 공통 문맥.
  final NodeContext ctx;

  /// [기능] ctx.statusOf()로 과목의 이수 상태(완료/미이수/목표/추천)를 구해 상태별 색을 고르고,
  ///        과목명·상태 꼬리표·두 줄 설명이 든 카드를 만든다.
  /// [UI/UX] 과목 카드 한 장. 완료·미이수는 학습 색, 목표 과목은 테두리와 바탕을 강조하며,
  ///        카드를 누르면 근거 시트(NodeSheet)가 열린다.
  /// [이전] RoadmapView.build(), PlanView.build()(재수강 추천 목록)
  /// [이후] NodeContext.statusOf(), StudyColors.from(), ctx.onTap(→ _StructureViewState._showNode)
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
