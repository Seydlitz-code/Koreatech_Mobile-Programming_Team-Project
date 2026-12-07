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

class _SettingsPageState extends State<SettingsPage> {
  /// 메뉴 화면을 떠났다 돌아오면 요약 문구(키 상태, 과목 수, 휴지통 수)를 다시 읽는다.
  Future<void> _open(Widget page) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) setState(() {});
  }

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

class _AiSettingsPageState extends State<AiSettingsPage> {
  late AiProvider _selected = widget.store.provider;
  late final _key = TextEditingController(
    text: widget.store.keyFor(_selected) ?? '',
  );
  bool _hidden = true;
  bool _checking = false;
  KeyCheck? _result;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _select(AiProvider p) => setState(() {
    _selected = p;
    _key.text = widget.store.keyFor(p) ?? '';
    _result = null;
  });

  /// 키가 맞는지 확인하고, 맞을 때만 저장하고 이 제공자로 바꾼다.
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

  void _pickModel(AiModel m) => setState(() {
    widget.store.setModel(_selected, m);
  });

  void _clear() => setState(() {
    widget.store.setKey(_selected, null);
    _key.clear();
    _result = null;
  });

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
