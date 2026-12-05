import 'package:material_ui/material_ui.dart';

import '../store.dart';
import 'courses_page.dart';

/// 설정: Claude API 키, 내 이수 내역.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.store});

  final AppStore store;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final _key = TextEditingController(text: widget.store.apiKey ?? '');
  bool _hidden = true;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _save() {
    widget.store.apiKey = _key.text;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            widget.store.apiKey == null ? 'API 키를 지웠습니다.' : 'API 키를 저장했습니다.',
          ),
        ),
      );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('설정')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Claude API 키',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            '질문의 의도 분석과 구조화에 Claude를 씁니다. Claude Console에서 만든 API 키를 넣어 주세요. '
            '키는 이 기기에만 저장됩니다. 키 없이도 [검색] 탭의 키워드 검색은 쓸 수 있습니다.',
            style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('apiKeyField'),
            controller: _key,
            obscureText: _hidden,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'API 키',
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
              FilledButton(onPressed: _save, child: const Text('저장')),
              const SizedBox(width: 12),
              Text(
                widget.store.apiKey == null ? '저장된 키 없음' : '저장된 키 있음',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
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
