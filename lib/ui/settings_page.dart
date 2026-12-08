// [파일] lib/ui/settings_page.dart
// [역할] 설정 메뉴 화면(AI 키 입력·학업 정보·휴지통으로 가는 목록)과 AI 키 입력 화면
//        (제공자 선택, API 키 확인 후 저장, 사용할 모델 선택)을 만든다.
import 'package:material_ui/material_ui.dart';

import '../ai/provider.dart';
import '../library.dart';
import '../store.dart';
import 'common.dart';
import 'courses_page.dart';
import 'trash_page.dart';

/// 설정 메뉴. 각 항목을 누르면 그 설정 화면이 열린다.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.store,
    required this.library,
    this.verify = verifyKey,
  });

  final AppStore store;
  final PdfLibrary library;

  /// 키 검사. AI 키 입력 화면으로 넘긴다. 테스트에서 가짜로 바꾼다.
  final KeyVerifier verify;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

/// [클래스] 설정 메뉴 화면의 상태. 하위 설정 화면을 열고 돌아오면 요약 문구를 새로 그린다.
class _SettingsPageState extends State<SettingsPage> {
  /// 메뉴 화면을 떠났다 돌아오면 요약 문구(키 상태, 과목 수, 휴지통 수)를 다시 읽는다.
  /// [기능] 받은 page를 새 화면으로 띄우고, 닫히면 setState로 메뉴를 다시 그린다.
  /// [UI/UX] 하위 설정에서 키·과목·휴지통을 바꾸고 돌아오면 메뉴의 요약이 바로 바뀌어 보인다.
  /// [이전] 사용자가 설정 메뉴 줄(AI 키 입력·학업 정보·휴지통)을 누를 때(_MenuTile의 onTap)
  /// [이후] Navigator.push(→ AiSettingsPage, CoursesPage, TrashPage)
  Future<void> _open(Widget page) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) setState(() {});
  }

  /// [기능] 저장소에서 키 상태·과목 수·휴지통 문서 수를 읽어 요약 문구를 만들고,
  ///      세 메뉴 줄을 GroupCard로 묶은 설정 화면을 그린다.
  /// [UI/UX] 설정 화면. "AI 키 입력 / 학업 정보 / 휴지통" 줄마다 현재 상태 요약이 보이고,
  ///      누르면 해당 설정 화면이 열린다.
  /// [이전] Flutter 프레임워크(위젯 생성 시, _open() 뒤 setState로 다시 그릴 때).
  ///      화면은 _AppShellState._openSettings()가 띄운다.
  /// [이후] AppStore.modelFor(), AppStore.courses(), PdfLibrary.trashed(), _open()
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final store = widget.store;
    final active = store.provider;
    final keyText = store.apiKey == null
        ? '키가 없습니다'
        : '${active.label} · ${store.modelFor(active).name} 사용 중';
    final trashCount = widget.library.trashed().length;
    return Scaffold(
      appBar: AppBar(title: const Text('설정')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.screen,
          AppSpace.sm,
          AppSpace.screen,
          AppSpace.section,
        ),
        children: [
          GroupCard(
            children: [
              _MenuTile(
                key: const Key('menuAi'),
                icon: Icons.key_outlined,
                title: 'AI 키 입력',
                subtitle: keyText,
                onTap: () =>
                    _open(AiSettingsPage(store: store, verify: widget.verify)),
              ),
              _MenuTile(
                key: const Key('menuCourses'),
                icon: Icons.school_outlined,
                title: '학업 정보',
                subtitle:
                    '들은 과목과 성적 ${store.courses().length}개 · 로드맵과 수강 계획에 쓰입니다',
                onTap: () => _open(CoursesPage(store: store)),
              ),
              _MenuTile(
                key: const Key('menuTrash'),
                icon: Icons.delete_outline,
                title: '휴지통',
                subtitle: trashCount == 0
                    ? '삭제한 문서가 없습니다'
                    : '삭제한 문서 $trashCount개 · 복원하거나 영구 삭제할 수 있어요',
                onTap: () => _open(TrashPage(library: widget.library)),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            '항목을 누르면 설정 화면이 열립니다.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// 설정 메뉴 한 줄: 아이콘, 제목, 요약, 화살표.
class _MenuTile extends StatelessWidget {
  const _MenuTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// [기능] 아이콘 타일, 제목, 회색 요약, 오른쪽 화살표로 된 ListTile을 만든다.
  /// [UI/UX] 설정 메뉴의 한 줄. 누르면 onTap으로 해당 설정 화면이 열린다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _SettingsPageState.build()
  /// [이후] IconTile, 누르면 onTap 콜백(_SettingsPageState._open())
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: IconTile(icon),
      title: Text(title, style: theme.textTheme.titleSmall),
      subtitle: Text(
        subtitle,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

/// AI 키 입력 화면: 제공자 선택, API 키 입력과 확인, 모델 선택.
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({
    super.key,
    required this.store,
    this.verify = verifyKey,
  });

  final AppStore store;

  /// 키 검사. 테스트에서 가짜로 바꾼다.
  final KeyVerifier verify;

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

/// [클래스] AI 키 입력 화면의 상태(고른 제공자, 키 입력값, 가림 여부, 확인 중 여부, 확인 결과).
class _AiSettingsPageState extends State<AiSettingsPage> {
  /// [기능] 화면에서 고른 제공자. 처음엔 현재 사용 중인 제공자.
  late AiProvider _selected = widget.store.provider;

  /// [기능] API 키 입력칸 컨트롤러. 고른 제공자의 저장된 키로 시작한다.
  late final _key = TextEditingController(
    text: widget.store.keyFor(_selected) ?? '',
  );

  /// [기능] 키 글자를 가릴지 여부.
  bool _hidden = true;

  /// [기능] 키 확인 요청 중인지 여부(버튼 잠금·로딩 표시용).
  bool _checking = false;

  /// [기능] 마지막 키 확인 결과. null이면 결과 띠를 숨긴다.
  KeyCheck? _result;

  /// [기능] 화면이 닫힐 때 키 입력 컨트롤러를 정리한다.
  /// [UI/UX] 없음(메모리 누수를 막는다)
  /// [이전] Flutter 프레임워크(위젯이 화면에서 빠질 때)
  /// [이후] 없음
  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  /// [기능] 제공자 p를 고른 상태로 바꾸고, 입력칸을 p의 저장된 키로 채우며 이전 확인 결과를 지운다.
  /// [UI/UX] 제공자 카드를 누르면 카드 강조가 옮겨 가고 키 입력칸·모델 목록이 그 제공자 것으로 바뀐다.
  /// [이전] 사용자가 _ProviderCard를 누를 때(onTap)
  /// [이후] AppStore.keyFor()
  void _select(AiProvider p) => setState(() {
    _selected = p;
    _key.text = widget.store.keyFor(p) ?? '';
    _result = null;
  });

  /// 키가 맞는지 확인하고, 맞을 때만 저장하고 이 제공자로 바꾼다.
  /// [기능] 입력한 키를 verify로 검사해 결과를 _result에 두고, 맞으면 키 저장·제공자 전환 후 스낵바를 띄운다.
  /// [UI/UX] [적용하기]를 누르면 "확인하는 중" 로딩이 돌고, 결과가 초록/빨강 띠로 뜬다.
  ///      성공하면 "이제 ○○ 키로 질문을 처리합니다." 알림이 나온다.
  /// [이전] 사용자가 [적용하기] 버튼을 누를 때(onPressed)
  /// [이후] widget.verify(기본 verifyKey()), AppStore.setKey(), AppStore.provider 설정
  Future<void> _apply() async {
    final provider = _selected;
    final key = _key.text.trim();
    setState(() {
      _checking = true;
      _result = null;
    });
    final r = await widget.verify(provider, key);
    if (!mounted) return;
    if (r.ok) {
      widget.store
        ..setKey(provider, key)
        ..provider = provider;
    }
    setState(() {
      _checking = false;
      _result = r;
    });
    if (r.ok) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('이제 ${provider.label} 키로 질문을 처리합니다.')),
        );
    }
  }

  /// [기능] 고른 제공자에서 사용할 모델을 m으로 저장하고 다시 그린다.
  /// [UI/UX] "사용할 모델" 목록에서 줄을 누르면 라디오 표시가 그 모델로 옮겨 간다.
  /// [이전] 사용자가 모델 목록의 ListTile을 누를 때(onTap)
  /// [이후] AppStore.setModel()
  void _pickModel(AiModel m) => setState(() {
    widget.store.setModel(_selected, m);
  });

  /// [기능] 고른 제공자의 저장된 키를 지우고 입력칸과 확인 결과를 비운다.
  /// [UI/UX] [키 지우기]를 누르면 입력칸이 비고 "키 저장됨" 표시와 모델 목록이 사라진다.
  /// [이전] 사용자가 [키 지우기] 버튼을 누를 때(onPressed)
  /// [이후] AppStore.setKey(null)
  void _clear() => setState(() {
    widget.store.setKey(_selected, null);
    _key.clear();
    _result = null;
  });

  /// [기능] 현재 사용 중 띠, 제공자 카드 줄, API 키 입력칸, 확인 결과 띠, [적용하기]/[키 지우기] 버튼,
  ///      (키가 저장돼 있으면) 모델 선택 목록을 그린다.
  /// [UI/UX] AI 키 입력 화면. 제공자를 고르고 키를 넣어 확인·저장하며, 보이기/숨기기 아이콘으로
  ///      키를 확인할 수 있다. 확인 중에는 버튼과 카드가 잠긴다.
  /// [이전] Flutter 프레임워크(위젯 생성 시, setState 후 다시 그릴 때).
  ///      화면은 _SettingsPageState._open()이 띄운다.
  /// [이후] _select(), _apply(), _clear(), _pickModel(), StatusBand, _ProviderCard,
  ///      AppStore.keyFor(), AppStore.modelFor()
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final store = widget.store;
    final active = store.provider;
    final saved = store.keyFor(_selected) != null;
    final r = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('설정')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.screen,
          AppSpace.sm,
          AppSpace.screen,
          AppSpace.section,
        ),
        children: [
          Text('AI 제공자와 API 키', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpace.xs),
          Text(
            '질문 분석과 구조화에 쓸 AI를 고르고 키를 넣어 주세요. '
            '키는 이 기기에만 저장됩니다.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          StatusBand(
            icon: store.apiKey == null
                ? Icons.power_off_outlined
                : Icons.bolt_outlined,
            text: store.apiKey == null
                ? '현재 사용 중: 없음'
                : '현재 사용 중: ${active.label} (${store.modelFor(active).name})',
            textKey: const Key('activeProvider'),
            tone: store.apiKey == null ? PillTone.neutral : PillTone.known,
          ),
          const SizedBox(height: AppSpace.xl),
          Text('제공자', style: theme.textTheme.titleSmall),
          const SizedBox(height: AppSpace.sm),
          Row(
            children: [
              for (final p in AiProvider.values) ...[
                if (p != AiProvider.values.first)
                  const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: _ProviderCard(
                    provider: p,
                    selected: p == _selected,
                    hasKey: store.keyFor(p) != null,
                    modelName: store.modelFor(p).name,
                    onTap: _checking ? null : () => _select(p),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpace.xl),
          TextField(
            key: const Key('apiKeyField'),
            controller: _key,
            obscureText: _hidden,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() => _result = null),
            decoration: InputDecoration(
              labelText: '${_selected.label} API 키',
              hintText: _selected == AiProvider.anthropic
                  ? 'sk-ant-로 시작'
                  : 'sk-로 시작',
              helperText: '[적용하기]를 누르면 키가 맞는지 확인한 뒤 저장해요. 키 없이도 키워드 검색은 돼요.',
              helperMaxLines: 2,
              prefixIcon: const Icon(Icons.key_outlined),
              suffixIcon: IconButton(
                tooltip: _hidden ? '보이기' : '숨기기',
                icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
          ),
          if (r != null) ...[
            const SizedBox(height: AppSpace.md),
            StatusBand(
              icon: r.ok ? Icons.check_circle : Icons.error_outline,
              text: r.message,
              tone: PillTone.known,
              error: !r.ok,
            ),
          ],
          const SizedBox(height: AppSpace.lg),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _checking ? null : _apply,
                  icon: _checking
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check),
                  label: Text(_checking ? '확인하는 중' : '적용하기'),
                ),
              ),
              if (saved) ...[
                const SizedBox(width: AppSpace.sm),
                OutlinedButton(
                  onPressed: _checking ? null : _clear,
                  child: const Text('키 지우기'),
                ),
              ],
            ],
          ),
          if (saved) ...[
            const SizedBox(height: AppSpace.xl),
            Text('사용할 모델', style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpace.sm),
            GroupCard(
              children: [
                for (final m in _selected.models)
                  ListTile(
                    key: Key('model-${m.id}'),
                    title: Text(m.name, style: theme.textTheme.titleSmall),
                    subtitle: Text(
                      m.id,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    trailing: Icon(
                      store.modelFor(_selected).id == m.id
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: store.modelFor(_selected).id == m.id
                          ? cs.primary
                          : cs.outline,
                    ),
                    selected: store.modelFor(_selected).id == m.id,
                    onTap: () => _pickModel(m),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 제공자 선택 카드: 이름, 모델, 키 저장 여부.
class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.provider,
    required this.selected,
    required this.hasKey,
    required this.modelName,
    required this.onTap,
  });

  final AiProvider provider;
  final bool selected;
  final bool hasKey;
  final String modelName;
  final VoidCallback? onTap;

  /// [기능] 선택 여부에 따라 테두리·배경색을 바꾼 카드에 라디오 아이콘, "키 저장됨" 알약,
  ///      제공자 이름, 모델 이름을 넣는다.
  /// [UI/UX] AI 키 입력 화면의 제공자 카드. 고른 카드는 파란 테두리로 강조되고 누르면 그 제공자가 선택된다.
  /// [이전] Flutter 프레임워크(위젯을 그릴 때). 사용처: _AiSettingsPageState.build()
  /// [이후] StatusPill, 누르면 onTap 콜백(_AiSettingsPageState._select())
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? cs.primaryContainer : cs.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? cs.primary : cs.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 20,
                      color: selected ? cs.primary : cs.outline,
                    ),
                    const Spacer(),
                    if (hasKey) const StatusPill('키 저장됨', tone: PillTone.known),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
                Text(provider.label, style: theme.textTheme.titleSmall),
                Text(
                  modelName,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
