// [파일] lib/ui/courses_page.dart
// [역할] 설정의 "학업 정보" 화면. 들은 과목·성적·학기·학점·이수구분을 입력·삭제하고 목록으로 보여 준다.
//        저장한 과목은 선수과목 로드맵과 졸업 수강 계획의 입력으로 쓰인다.
import 'package:material_ui/material_ui.dart';

import '../store.dart';

/// 내가 들은 과목과 성적. 이수 로드맵과 졸업 수강 계획의 입력이 된다.
class CoursesPage extends StatefulWidget {
  const CoursesPage({super.key, required this.store});

  final AppStore store;

  @override
  State<CoursesPage> createState() => _CoursesPageState();
}

/// [클래스] 이수 내역 화면의 상태(입력칸 컨트롤러와 고른 이수구분).
class _CoursesPageState extends State<CoursesPage> {
  /// [기능] 과목명 입력칸.
  final _name = TextEditingController();

  /// [기능] 성적 입력칸(비우면 수강 중).
  final _grade = TextEditingController();

  /// [기능] 학기 입력칸.
  final _term = TextEditingController();

  /// [기능] 학점 입력칸(기본 3).
  final _credits = TextEditingController(text: '3');

  /// [기능] 드롭다운에서 고른 이수구분.
  String? _category;

  /// [기능] 화면이 닫힐 때 입력칸 컨트롤러 네 개를 정리한다.
  /// [UI/UX] 없음(메모리 누수를 막는다)
  /// [이전] Flutter 프레임워크(위젯이 화면에서 빠질 때)
  /// [이후] 없음
  @override
  void dispose() {
    _name.dispose();
    _grade.dispose();
    _term.dispose();
    _credits.dispose();
    super.dispose();
  }

  /// [기능] 과목명이 비어 있지 않으면 입력값(성적·학기·학점·이수구분)으로 과목을 저장하고
  ///      과목명·성적 칸을 비운 뒤 다시 그린다. 학점은 숫자가 아니면 0.
  /// [UI/UX] [추가]를 누르면 아래 목록에 과목이 바로 나타나고, 학기·학점·이수구분은 남겨 둬
  ///      같은 학기 과목을 연달아 넣기 쉽다.
  /// [이전] 사용자가 [추가] 버튼을 누를 때(onPressed)
  /// [이후] AppStore.addCourse()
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

  /// [기능] 학점 v가 정수면 소수점 없이(3.0 → "3"), 아니면 그대로(1.5 → "1.5") 글자로 바꾼다.
  /// [UI/UX] 과목 줄에 "3학점"처럼 깔끔하게 보이게 한다.
  /// [이전] _CoursesPageState.build()(과목 줄의 부제)
  /// [이후] 없음(값만 돌려준다)
  static String _num(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// [기능] 안내 문구, 과목명·성적·학기·학점 입력칸, 이수구분 드롭다운, [추가] 버튼, 저장된 과목 목록을 그린다.
  ///      목록 줄은 성적(F면 빨강, 비면 "수강중"), 학기·이수구분·학점, 삭제 버튼으로 이루어진다.
  /// [UI/UX] "내 이수 내역" 화면. 과목을 넣고 지우면 목록이 즉시 바뀐다.
  /// [이전] Flutter 프레임워크(위젯 생성 시, setState 후 다시 그릴 때).
  ///      화면은 _SettingsPageState._open()이 띄운다.
  /// [이후] AppStore.courses(), _add(), _num(), AppStore.removeCourse()(삭제 버튼)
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
            decoration: const InputDecoration(labelText: '과목명'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('courseGrade'),
                  controller: _grade,
                  decoration: const InputDecoration(labelText: '성적 (예: B+, F)'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _term,
                  decoration: const InputDecoration(
                    labelText: '학기 (예: 2학년 1학기)',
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
                  decoration: const InputDecoration(labelText: '학점'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: const Key('courseCategory'),
                  initialValue: _category,
                  decoration: const InputDecoration(labelText: '이수구분'),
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
