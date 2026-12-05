import 'package:material_ui/material_ui.dart';

import '../store.dart';
import 'common.dart';
import 'structure/structure_view.dart';

/// 점검 탭: 지도에서 표시한 개념을 모아 본다. 모르는 개념부터.
class CheckTab extends StatelessWidget {
  const CheckTab({
    super.key,
    required this.checks,
    required this.onAsk,
    required this.onChange,
  });

  final List<CheckEntry> checks;
  final void Function(String question) onAsk;
  final void Function(String label, Understanding? state) onChange;

  @override
  Widget build(BuildContext context) {
    final unknown = checks
        .where((c) => c.state == Understanding.unknown)
        .toList();
    final known = checks.where((c) => c.state == Understanding.known).toList();
    final total = checks.length;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const PageHeader(
          title: '학습 점검',
          subtitle: '지도에서 알아요·모르겠어요로 표시한 개념입니다. 모르는 개념을 눌러 다시 물어보세요.',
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
                    '$total개 중 ${known.length}개 이해',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: known.length / total,
                      minHeight: 8,
                      color: knownColor,
                      backgroundColor: unknownColor.withValues(alpha: 0.35),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (unknown.isNotEmpty) ...[
            const SizedBox(height: 20),
            SectionTitle('모르겠어요 ${unknown.length}'),
            for (final c in unknown) _row(context, c),
          ],
          if (known.isNotEmpty) ...[
            const SizedBox(height: 20),
            SectionTitle('알아요 ${known.length}'),
            for (final c in known) _row(context, c),
          ],
        ],
      ],
    );
  }

  Widget _row(BuildContext context, CheckEntry c) {
    final isKnown = c.state == Understanding.known;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          isKnown ? Icons.check_circle : Icons.help,
          color: isKnown ? knownColor : unknownColor,
        ),
        title: Text(c.label),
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
