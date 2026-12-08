// [파일] lib/ui/maps_tab.dart
// [역할] 지도 탭 화면. 질문해서 만든(저장된) 지식 지도 목록을 보여 주고, 열기·삭제를 받아
//        AppShell의 콜백으로 넘긴다.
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

  /// [기능] 저장된 지도 목록을 받아 머리글과 지도 카드 목록(없으면 빈 화면 안내)을 그린다.
  /// [UI/UX] 각 지도는 종류 아이콘·제목·종류·날짜·질문으로 보이고, 누르면 열리며 휴지통 아이콘으로 삭제한다.
  /// [이전] Flutter 프레임워크(AppShell이 다시 그릴 때 위젯 생성)
  /// [이후] kindIcon(), _date(), onOpen(→ _AppShellState._openMap()),
  ///      onDelete(→ _AppShellState._confirmDeleteMap())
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

  /// [기능] 날짜를 "M월 D일" 문자열로 바꾼다.
  /// [UI/UX] 지도 목록에 만든 날짜가 짧게 보인다.
  /// [이전] MapsTab.build()
  /// [이후] 없음(값만 돌려준다)
  static String _date(DateTime d) => '${d.month}월 ${d.day}일';
}
