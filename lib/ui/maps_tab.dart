import 'package:material_ui/material_ui.dart';

import '../store.dart';
import 'ask_tab.dart';
import 'common.dart';

/// 지도 탭: 지금까지 만든 결과 목록.
class MapsTab extends StatelessWidget {
  const MapsTab({
    super.key,
    required this.maps,
    required this.onOpen,
    required this.onDelete,
  });

  final List<SavedMap> maps;
  final void Function(SavedMap) onOpen;
  final void Function(SavedMap) onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.sm,
        AppSpace.screen,
        AppSpace.section,
      ),
      children: [
        const PageHeader(title: '내 지도', subtitle: '질문해서 만든 결과가 여기에 모입니다.'),
        if (maps.isEmpty)
          const EmptyState(
            icon: Icons.hub_outlined,
            message: '아직 만든 지도가 없습니다.\n[홈]에서 질문해 보세요.',
          )
        else
          GroupCard(
            children: [
              for (final m in maps)
                ListTile(
                  leading: IconTile(kindIcon(m.structure.kind)),
                  title: Text(
                    m.structure.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  subtitle: Text(
                    '${m.structure.kind.label} · ${_date(m.createdAt)}\n${m.question}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  isThreeLine: true,
                  onTap: () => onOpen(m),
                  trailing: IconButton(
                    tooltip: '삭제',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => onDelete(m),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  static String _date(DateTime d) => '${d.month}월 ${d.day}일';
}
