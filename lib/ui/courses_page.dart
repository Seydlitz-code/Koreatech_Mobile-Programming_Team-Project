import 'package:material_ui/material_ui.dart';

import '../store.dart';

/// 내가 들은 과목과 성적. 이수 로드맵과 졸업 수강 계획의 입력이 된다.
class CoursesPage extends StatefulWidget {
  const CoursesPage({super.key, required this.store});

  final AppStore store;

  @override
  State<CoursesPage> createState() => _CoursesPageState();
}

class _CoursesPageState extends State<CoursesPage> {
  final _name = TextEditingController();
  final _grade = TextEditingController();
  final _term = TextEditingController();
  final _credits = TextEditingController(text: '3');
  String? _category;

  @override
  void dispose() {
    _name.dispose();
    _grade.dispose();
    _term.dispose();
    _credits.dispose();
    super.dispose();
  }

  void _add() {
    if (_name.text.trim().isEmpty) return;
    widget.store.addCourse(
      _name.text,
      grade: _grade.text,
      term: _term.text,
      credits: double.tryParse(_credits.text.trim()) ?? 0,
      category: _category ?? '',
    );
    _name.clear();
    _grade.clear();
    setState(() {});
  }

  static String _num(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final courses = widget.store.courses();
    return Scaffold(
      appBar: AppBar(title: const Text('내 이수 내역')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            '들은 과목을 넣어 두면 선수과목 로드맵에서 이수 여부를 표시하고, '
            '졸업 계획에서 재수강·계절학기를 추천할 수 있습니다. 수강 중이면 성적은 비워 두세요. '
            '학점과 이수구분을 넣으면 졸업요건 영역별 이수 학점을 앱이 직접 계산합니다.',
            style: TextStyle(color: scheme.onSurfaceVariant, height: 1.5),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('courseName'),
            controller: _name,
            decoration: const InputDecoration(
              labelText: '과목명',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('courseGrade'),
                  controller: _grade,
                  decoration: const InputDecoration(
                    labelText: '성적 (예: B+, F)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _term,
                  decoration: const InputDecoration(
                    labelText: '학기 (예: 2학년 1학기)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              SizedBox(
                width: 110,
                child: TextField(
                  key: const Key('courseCredits'),
                  controller: _credits,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: '학점',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: const Key('courseCategory'),
                  initialValue: _category,
                  decoration: const InputDecoration(
                    labelText: '이수구분',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final c in AppStore.categories)
                      DropdownMenuItem(value: c, child: Text(c)),
                  ],
                  onChanged: (v) => setState(() => _category = v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: const Text('추가'),
            ),
          ),
          const SizedBox(height: 16),
          if (courses.isEmpty)
            Text(
              '아직 입력한 과목이 없습니다.',
              style: TextStyle(color: scheme.onSurfaceVariant),
            )
          else
            Card(
              elevation: 0,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final c in courses)
                    ListTile(
                      title: Text(c.name),
                      subtitle: () {
                        final info = [
                          if (c.term.isNotEmpty) c.term,
                          if (c.category.isNotEmpty) c.category,
                          if (c.credits > 0) '${_num(c.credits)}학점',
                        ].join(' · ');
                        return info.isEmpty ? null : Text(info);
                      }(),
                      leading: SizedBox(
                        width: 40,
                        child: Text(
                          c.grade.isEmpty ? '수강중' : c.grade,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: c.grade.startsWith('F')
                                ? scheme.error
                                : scheme.primary,
                          ),
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: '삭제',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () {
                          widget.store.removeCourse(c.id);
                          setState(() {});
                        },
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
