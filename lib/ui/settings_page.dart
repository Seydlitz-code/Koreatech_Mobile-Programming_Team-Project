import 'package:material_ui/material_ui.dart';

import '../ai/provider.dart';
import '../store.dart';
import 'courses_page.dart';

/// 설정: AI 제공자와 API 키, 내 이수 내역.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.store, this.verify = verifyKey});

  final AppStore store;

  /// 키 검사. 테스트에서 가짜로 바꾼다.
  final KeyVerifier verify;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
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

  void _clear() => setState(() {
    widget.store.setKey(_selected, null);
    _key.clear();
    _result = null;
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final store = widget.store;
    final active = store.provider;
    final saved = store.keyFor(_selected) != null;
    final r = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('설정')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'AI 제공자와 API 키',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            '질문의 의도 분석과 구조화에 쓸 AI를 고르고 그 회사의 API 키를 넣어 주세요. '
            '[적용하기]를 누르면 키가 맞는지 확인한 뒤 저장합니다. '
            '키는 이 기기에만 저장됩니다. 키 없이도 [검색] 탭의 키워드 검색은 쓸 수 있습니다.',
            style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
          ),
          const SizedBox(height: 12),
          Text(
            store.apiKey == null
                ? '현재 사용 중: 없음'
                : '현재 사용 중: ${active.label} (${active.modelName})',
            key: const Key('activeProvider'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          SegmentedButton<AiProvider>(
            segments: [
              for (final p in AiProvider.values)
                ButtonSegment(value: p, label: Text(p.label)),
            ],
            selected: {_selected},
            onSelectionChanged: _checking ? null : (v) => _select(v.single),
          ),
          const SizedBox(height: 12),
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
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: _hidden ? '보이기' : '숨기기',
                icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton.icon(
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
              const SizedBox(width: 8),
              if (saved)
                TextButton(
                  onPressed: _checking ? null : _clear,
                  child: const Text('키 지우기'),
                ),
            ],
          ),
          if (r != null) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  r.ok ? Icons.check_circle : Icons.error_outline,
                  size: 18,
                  color: r.ok ? const Color(0xFF12A46B) : scheme.error,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    r.message,
                    style: TextStyle(
                      color: r.ok ? const Color(0xFF12A46B) : scheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const Divider(height: 40),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.school_outlined),
            title: const Text('내 이수 내역'),
            subtitle: Text(
              '들은 과목과 성적 ${widget.store.courses().length}개 · 로드맵과 수강 계획에 쓰입니다',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CoursesPage(store: widget.store),
                ),
              );
              if (mounted) setState(() {});
            },
          ),
        ],
      ),
    );
  }
}
