// [파일] lib/ui/structure/plan_view.dart
// [역할] AI가 만든 결과 구조 중 '졸업 수강 계획(plan)' 종류를 그리는 화면 조각.
//        이수 학점 진행 막대(내 이수 내역으로 다시 계산), 재수강 추천 과목, 남은 학기별 과목 칩을 보여 준다.
import 'package:material_ui/material_ui.dart';

import '../../ai/pipeline.dart' show courseMetrics;
import '../../ai/structure.dart';
import '../common.dart';
import 'roadmap_view.dart';
import 'structure_view.dart';

/// 졸업 수강 계획: 이수 학점 막대, 재수강 추천, 남은 학기별 과목.
class PlanView extends StatelessWidget {
  const PlanView({super.key, required this.ctx});

  /// [기능] 구조·저장소·블록 탭 콜백을 묶은 공통 문맥.
  final NodeContext ctx;

  /// [기능] 저장소의 이수 내역(store.courses())으로 학점 지표를 courseMetrics()로 다시 계산하고,
  ///        재수강 역할 노드와 학기 그룹(재수강 제외)을 골라 학점 카드·재수강 추천·남은 학기 목록을 만든다.
  /// [UI/UX] 영역별 '이수/필요 학점' 진행 막대 카드, '재수강 추천' 과목 카드(CourseTile), '남은 학기'별
  ///        과목 칩이 차례로 보이고, 과목을 누르면 근거 시트(NodeSheet)가 열린다.
  /// [이전] Flutter 프레임워크(위젯 생성 시) ← _StructureViewState.build()가 StructureKind.plan일 때 생성
  /// [이후] AppStore.courses(), courseMetrics(), KnowledgeStructure.withRole()/groups, _n(),
  ///        SectionTitle, CourseTile, ctx.onTap(→ _StructureViewState._showNode)
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = ctx.structure;
    // 저장된 숫자 대신 지금의 이수 내역으로 다시 더한다(이수 내역을 고친 뒤에도 맞게).
    // 이수 내역이 없고 앱이 계산한 적도 없으면 자료의 숫자를 그대로 둔다.
    final courses = ctx.store.courses();
    final metrics = courses.isEmpty && !s.metrics.any((m) => m.computed)
        ? s.metrics
        : courseMetrics(s.metrics, courses);
    final retakes = s.withRole(NodeRole.retake);
    final semesters = [
      for (final g in s.groups)
        if (g.$2.any((n) => n.role != NodeRole.retake))
          (g.$1, g.$2.where((n) => n.role != NodeRole.retake).toList()),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (metrics.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  for (final m in metrics)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(m.label)),
                              Text(
                                '${_n(m.current)} / ${_n(m.required)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: m.ratio,
                              minHeight: 8,
                              backgroundColor: scheme.surfaceContainerHighest,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (metrics.any((m) => m.computed))
                    Text(
                      '이수 학점은 내 이수 내역(성적이 있는 과목)으로 앱이 계산했고, '
                      '필요 학점은 자료에서 가져왔습니다.',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (retakes.isNotEmpty) ...[
          const SizedBox(height: 16),
          const SectionTitle('재수강 추천'),
          for (final n in retakes) CourseTile(node: n, ctx: ctx),
        ],
        if (semesters.isNotEmpty) ...[
          const SizedBox(height: 16),
          const SectionTitle('남은 학기'),
          for (final (name, nodes) in semesters)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 76,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        name,
                        style: TextStyle(
                          color: scheme.primary,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final n in nodes)
                          ActionChip(
                            label: Text(n.label),
                            onPressed: () => ctx.onTap(n),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  /// [기능] 학점 숫자를 글자로 바꾼다. 정수면 소수점 없이, 아니면 소수 첫째 자리까지.
  /// [UI/UX] '130 / 130', '64.5 / 130'처럼 학점이 깔끔하게 보이게 한다.
  /// [이전] PlanView.build()
  /// [이후] 없음(값만 돌려준다)
  static String _n(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
}
