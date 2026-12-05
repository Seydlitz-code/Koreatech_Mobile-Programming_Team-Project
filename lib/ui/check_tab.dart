import 'package:material_ui/material_ui.dart';

import '../library.dart';
import '../store.dart';
import 'common.dart';
import 'structure/structure_view.dart';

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

  static const _other = '기타';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = now ?? DateTime.now();
    final total = checks.length;
    final known = checks.where((c) => c.state == Understanding.known).length;
    final byQuiz = checks.where((c) => c.source == 'quiz').length;
    final titles = {for (final d in docs) d.id: d.title};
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

    return ListView(
      padding: const EdgeInsets.all(20),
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
          Card(
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '$total개 중 $known개 이해',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  if (byQuiz > 0)
                    Text(
                      '퀴즈로 확인 $byQuiz · 스스로 표시 ${total - byQuiz}',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: known / total,
                      minHeight: 8,
                      color: knownColor,
                      backgroundColor: unknownColor.withValues(alpha: 0.35),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 0,
            color: scheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    due.isEmpty ? '오늘 복습할 개념이 없어요' : '오늘 복습할 개념 ${due.length}개',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  Text(
                    due.isEmpty
                        ? (next == null
                              ? ''
                              : '다음 복습: ${next.month}월 ${next.day}일')
                        : dueByDoc.entries
                              .map((e) => '${e.key} ${e.value}')
                              .join(' · '),
                    style: TextStyle(color: scheme.onPrimaryContainer),
                  ),
                  if (due.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () => onQuiz('복습 퀴즈', due),
                      icon: const Icon(Icons.quiz_outlined),
                      label: const Text('복습 퀴즈 시작'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          for (final name in names) ...[
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
                Text(
                  '모름 ${groups[name]!.where((c) => c.state == Understanding.unknown).length}'
                  ' / 전체 ${groups[name]!.length}',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
            if (name != _other)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => onQuiz('$name 퀴즈', groups[name]!),
                  icon: const Icon(Icons.quiz_outlined, size: 18),
                  label: const Text('이 자료로 퀴즈'),
                ),
              ),
            for (final c in groups[name]!) _row(context, c, t),
          ],
        ],
      ],
    );
  }

  Widget _row(BuildContext context, CheckEntry c, DateTime t) {
    final isKnown = c.state == Understanding.known;
    final days = (c.dueAt.difference(t).inHours / 24).ceil();
    final when = c.isDue(t) ? '오늘 복습' : '$days일 뒤 복습';
    final sub = [
      when,
      if (c.source == 'quiz') '퀴즈로 확인',
      if (c.page != null) '${c.page}쪽',
    ].join(' · ');
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          isKnown ? Icons.check_circle : Icons.help,
          color: isKnown ? knownColor : unknownColor,
        ),
        title: Text(c.label),
        subtitle: Text(sub),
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
      ),
    );
  }
}
