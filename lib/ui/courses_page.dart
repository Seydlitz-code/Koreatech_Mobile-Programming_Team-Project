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

  @override
  void dispose() {
    _name.dispose();
    _grade.dispose();
    _term.dispose();
    super.dispose();
  }

  void _add() {
    if (_name.text.trim().isEmpty) return;
    widget.store.addCourse(_name.text, grade: _grade.text, term: _term.text);
    _name.clear();
    _grade.clear();
    setState(() {});
  }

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
            '졸업 계획에서 재수강·계절학기를 추천할 수 있습니다. 수강 중이면 성적은 비워 두세요.',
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
                      subtitle: c.term.isEmpty ? null : Text(c.term),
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
