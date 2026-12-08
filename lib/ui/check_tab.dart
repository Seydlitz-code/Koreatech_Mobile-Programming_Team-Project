// [파일] lib/ui/check_tab.dart
// [역할] 점검 탭 화면. 지도·퀴즈에서 표시한 개념(앎/모름)을 자료별로 묶어 보여 주고, 오늘 복습할
//        개념 수·이해율을 알려 주며 복습 퀴즈·자료별 퀴즈·다시 질문하기를 AppShell로 넘긴다.
import 'package:material_ui/material_ui.dart';

import '../library.dart';
import '../store.dart';
import 'common.dart';
import 'theme.dart';

/// 점검 탭: 표시한 개념을 자료별로 묶고, 오늘 복습할 개념을 퀴즈로 확인한다.
class CheckTab extends StatelessWidget {
  const CheckTab({
    super.key,
    required this.checks,
    required this.docs,
    required this.onAsk,
    required this.onChange,
    required this.onQuiz,
    this.now,
  });

  final List<CheckEntry> checks;
  final List<PdfDoc> docs;
  final void Function(String question) onAsk;
  final void Function(String label, Understanding? state) onChange;

  /// [title]로 [entries] 개념의 퀴즈를 연다.
  final void Function(String title, List<CheckEntry> entries) onQuiz;

  /// 테스트용 현재 시각.
  final DateTime? now;

  /// [기능] 자료함에 없는 문서(또는 문서 없음)의 개념을 묶는 그룹 이름.
  static const _other = '기타';

  /// [기능] 개념 기록으로 이해율·오늘 복습 대상·다음 복습일을 계산하고 자료별로 묶어 정렬해 화면을 그린다.
  /// [UI/UX] 상단에 '오늘 복습할 개념 n개'와 복습 퀴즈 버튼, 이해율 막대, 그 아래 자료별 개념 목록과
  ///      '이 자료로 퀴즈' 버튼이 보인다. 기록이 없으면 빈 화면 안내.
  /// [이전] Flutter 프레임워크(AppShell이 다시 그릴 때 위젯 생성)
  /// [이후] CheckEntry.isDue(), StudyColors.from(), _row(), onQuiz(→ _AppShellState._quiz())
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = now ?? DateTime.now();
    final total = checks.length;
    final known = checks.where((c) => c.state == Understanding.known).length;
    final byQuiz = checks.where((c) => c.source == 'quiz').length;
    final titles = {for (final d in docs) d.id: d.title};

    /// [기능] 개념이 속한 자료 제목을 돌려준다(없으면 '기타').
    String docOf(CheckEntry c) => titles[c.docId] ?? _other;

    final due = checks.where((c) => c.isDue(t)).toList()
      ..sort((a, b) {
        if (a.state != b.state) {
          return a.state == Understanding.unknown ? -1 : 1;
        }
        return a.dueAt.compareTo(b.dueAt);
      });
    final dueByDoc = <String, int>{};
    for (final c in due) {
      dueByDoc[docOf(c)] = (dueByDoc[docOf(c)] ?? 0) + 1;
    }
    final next = checks.isEmpty
        ? null
        : checks
              .where((c) => !c.isDue(t))
              .map((c) => c.dueAt)
              .fold<DateTime?>(
                null,
                (m, d) => m == null || d.isBefore(m) ? d : m,
              );

    // 자료별 묶음. 안에서는 복습 대상 → 모름 → 앎.
    final groups = <String, List<CheckEntry>>{};
    for (final c in checks) {
      groups.putIfAbsent(docOf(c), () => []).add(c);
    }

    /// [기능] 정렬 순위: 복습 대상 0, 모름 1, 앎 2.
    int rank(CheckEntry c) => c.isDue(t)
        ? 0
        : c.state == Understanding.unknown
        ? 1
        : 2;
    for (final list in groups.values) {
      list.sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.dueAt.compareTo(b.dueAt);
      });
    }
    final names = groups.keys.toList()
      ..sort((a, b) => a == _other ? 1 : (b == _other ? -1 : 0));

    final theme = Theme.of(context);
    final study = StudyColors.from(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.sm,
        AppSpace.screen,
        AppSpace.section,
      ),
      children: [
        const PageHeader(
          title: '학습 점검',
          subtitle: '지도와 퀴즈에서 표시한 개념입니다. 개념을 누르면 다시 물어봅니다.',
        ),
        if (total == 0)
          const EmptyState(
            icon: Icons.fact_check_outlined,
            message: '아직 표시한 개념이 없습니다.\n지도에서 블록을 눌러 표시해 보세요.',
          )
        else ...[
          // 이 화면의 주인공: 오늘 복습.
          Container(
            padding: const EdgeInsets.all(AppSpace.xl),
            decoration: BoxDecoration(
              color: due.isEmpty ? scheme.primaryContainer : scheme.primary,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      due.isEmpty ? Icons.event_available : Icons.today,
                      color: due.isEmpty
                          ? scheme.onPrimaryContainer
                          : scheme.onPrimary,
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: Text(
                        due.isEmpty
                            ? '오늘 복습할 개념이 없어요'
                            : '오늘 복습할 개념 ${due.length}개',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: due.isEmpty
                              ? scheme.onPrimaryContainer
                              : scheme.onPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  due.isEmpty
                      ? (next == null
                            ? ''
                            : '다음 복습: ${next.month}월 ${next.day}일')
                      : dueByDoc.entries
                            .map((e) => '${e.key} ${e.value}')
                            .join(' · '),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: due.isEmpty
                        ? scheme.onPrimaryContainer
                        : scheme.onPrimary.withValues(alpha: 0.85),
                  ),
                ),
                if (due.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.lg),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: scheme.onPrimary,
                      foregroundColor: scheme.primary,
                    ),
                    onPressed: () => onQuiz('복습 퀴즈', due),
                    icon: const Icon(Icons.quiz_outlined),
                    label: const Text('복습 퀴즈 시작'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          Container(
            padding: const EdgeInsets.all(AppSpace.lg),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$total개 중 $known개 이해',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    Text(
                      '${(known * 100 / total).round()}%',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: study.known,
                      ),
                    ),
                  ],
                ),
                if (byQuiz > 0)
                  Text(
                    '퀴즈로 확인 $byQuiz · 스스로 표시 ${total - byQuiz}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: AppSpace.sm),
                LinearProgressIndicator(
                  value: known / total,
                  color: study.known,
                  backgroundColor: study.unknownContainer,
                ),
              ],
            ),
          ),
          for (final name in names) ...[
            const SizedBox(height: AppSpace.xxl),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        '모름 ${groups[name]!.where((c) => c.state == Understanding.unknown).length}'
                        ' / 전체 ${groups[name]!.length}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (name != _other)
                  FilledButton.tonalIcon(
                    onPressed: () => onQuiz('$name 퀴즈', groups[name]!),
                    icon: const Icon(Icons.quiz_outlined, size: 18),
                    label: const Text('이 자료로 퀴즈'),
                  ),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
            GroupCard(
              children: [for (final c in groups[name]!) _row(context, c, t)],
            ),
          ],
        ],
      ],
    );
  }

  /// [기능] 개념 한 줄(앎/모름 아이콘, 이름, 복습까지 남은 날·출처·쪽, 표시 바꾸기 메뉴)을 만든다.
  /// [UI/UX] 개념을 누르면 "OO이(가) 이해가 안 돼"로 다시 질문하고, ⋮ 메뉴로 앎/모름/지우기를 바꾼다.
  ///      오늘 복습할 개념은 굵게 강조된다.
  /// [이전] CheckTab.build()
  /// [이후] CheckEntry.isDue(), StudyColors.from(), onAsk(→ _AppShellState._ask()),
  ///      onChange(→ AppStore.setUnderstanding())
  Widget _row(BuildContext context, CheckEntry c, DateTime t) {
    final theme = Theme.of(context);
    final study = StudyColors.from(context);
    final isKnown = c.state == Understanding.known;
    final days = (c.dueAt.difference(t).inHours / 24).ceil();
    final due = c.isDue(t);
    final sub = [
      due ? '오늘 복습' : '$days일 뒤 복습',
      if (c.source == 'quiz') '퀴즈로 확인',
      if (c.page != null) '${c.page}쪽',
    ].join(' · ');
    return ListTile(
      leading: Icon(
        isKnown ? Icons.check_circle : Icons.help,
        color: isKnown ? study.known : study.unknown,
      ),
      title: Text(c.label, style: theme.textTheme.titleSmall),
      subtitle: Text(
        sub,
        style: theme.textTheme.bodySmall?.copyWith(
          color: due
              ? study.onUnknownContainer
              : theme.colorScheme.onSurfaceVariant,
          fontWeight: due ? FontWeight.w700 : null,
        ),
      ),
      onTap: () => onAsk('${c.label}이(가) 이해가 안 돼'),
      trailing: PopupMenuButton<String>(
        tooltip: '표시 바꾸기',
        onSelected: (v) => onChange(c.label, switch (v) {
          'known' => Understanding.known,
          'unknown' => Understanding.unknown,
          _ => null,
        }),
        itemBuilder: (_) => [
          if (!isKnown)
            const PopupMenuItem(value: 'known', child: Text('알아요로 바꾸기')),
          if (isKnown)
            const PopupMenuItem(value: 'unknown', child: Text('모르겠어요로 바꾸기')),
          const PopupMenuItem(value: 'clear', child: Text('표시 지우기')),
        ],
      ),
    );
  }
}
