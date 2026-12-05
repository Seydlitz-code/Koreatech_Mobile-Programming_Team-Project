import 'package:material_ui/material_ui.dart';

import '../../ai/pipeline.dart' show courseMetrics;
import '../../ai/structure.dart';
import '../common.dart';
import 'roadmap_view.dart';
import 'structure_view.dart';

/// 졸업 수강 계획: 이수 학점 막대, 재수강 추천, 남은 학기별 과목.
class PlanView extends StatelessWidget {
  const PlanView({super.key, required this.ctx});

  final NodeContext ctx;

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

  static String _n(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
}
