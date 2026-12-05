# PDF 검색 도우미

강의자료·대학요람 PDF를 등록하고 질문하면, 답을 질문에 맞는 구조(개념 지도, 원인·해결 트리, 흐름도, 이수 로드맵, 학기 계획표)로 보여 주는 Android 앱
키워드 검색은 어순이나 띄어쓰기가 원문과 달라도 찾아줍니다. (`공학 융합계열` ↔ `융합 공학 계열`)
화면 설계 초안: `docs/design/app-draft.html`

## 질문 처리 방식

기존 RAG(질의 → 검색 → 답변 → 시각화)와 달리, 검색 전에 보여 줄 구조부터 정합니다.

1. **의도 분석 · 구조 설계 · 검색 질의 생성** (작은 모델 호출 1회: Claude Haiku 5.5 또는 GPT-5 mini, `ai/pipeline.dart`)
2. **문서 검색**: 만든 검색어로 기존 로컬 검색 엔진에서 원문 조각을 모음
3. **지식 구조화** (Claude Opus 5.5 또는 GPT-5 호출 1회): 원문 조각만 근거로, 정해진 JSON 스키마(`ai/structure.dart`)에 맞춰 노드를 만듦
   - **인용 검증**: 블록의 인용문이 실제 원문에 있는지 앱이 확인하고, 없으면 "근거 미확인"으로 표시
   - **학점 계산**: 계획표의 영역별 이수 학점은 LLM이 아니라 앱이 이수 내역(학점·이수구분)으로 더함
4. **시각화**: 구조 종류별 화면(`ui/structure/`)이 JSON을 그림. 블록마다 원문 근거 쪽수와 자기 점검(알아요/모르겠어요)

AI는 [홈 → 설정]에서 Anthropic(Claude) 또는 OpenAI(GPT) 중 하나를 고르고 그 회사의 API 키를 입력합니다. [적용하기]를 누르면 모델 목록 조회(과금 없음)로 키가 맞는지 확인한 뒤에만 저장하고, 이후 질문은 그 제공자로 처리합니다. 키는 기기 안 SQLite에만 저장하고 저장소에는 넣지 않습니다. 키가 없어도 [검색] 탭의 키워드 검색은 동작합니다.

## 현재 상태

| 항목 | 상태 |
|---|---|
| DB 스키마 (`db.dart`) | 완료 |
| PDF 추출 + 청킹 + 저장 (`indexer.dart`) | 완료 |
| 검색/점수 계산 (`search.dart`) | 완료 |
| UI (홈 / 지도 / 검색 / 자료함 / 점검 탭, 뷰어) | 완료 (3차) |
| 질문 → 구조화 결과 (`ai/`, `ui/structure/`) | 완료 (1차, 실제 API로는 미검증) |
| 자기 점검, 저장된 지도, 이수 내역 (`store.dart`) | 완료 |

## 파일 역할

| 파일 | 역할 |
|---|---|
| `lib/db.dart` | SQLite 테이블(`document`, `chunk`) 정의, 공백 제거 함수 `compact()` |
| `lib/indexer.dart` | PDF를 페이지별로 읽어 400자 단위로 잘라 DB에 저장. 중단 후 이어서 처리 가능 |
| `lib/search.dart` | 검색어를 토큰으로 나눠 후보 조회, 점수 계산, 미리보기 생성 |
| `lib/library.dart` | PDF 가져오기(앱 폴더로 복사 + 색인), 문서 목록, 삭제 |
| `lib/main.dart` | 초기화(pdfrx, DB) 후 앱 실행 |
| `lib/store.dart` | 설정(API 키), 자기 점검, 저장된 지도, 이수 내역 테이블 |
| `lib/ai/structure.dart` | 지식 구조 모델과 structured outputs용 JSON 스키마 |
| `lib/ai/claude_client.dart` | Messages API HTTP 호출(claude-opus-5-5, JSON 스키마 출력) |
| `lib/ai/pipeline.dart` | 질문 처리 단계와 프롬프트 |
| `lib/ui/app_shell.dart` | 첫 화면: 하단 탭(홈/지도/검색/자료함/점검), 문서·색인 상태, 질문 실행 |
| `lib/ui/ask_tab.dart` | 홈 탭: 질문 입력, 자주 하는 질문, 자료함 요약, 최근 지도 |
| `lib/ui/result_page.dart` | 처리 단계 표시 후 결과 구조 화면, 같은 질문이면 저장된 결과 재사용 |
| `lib/ui/compare_page.dart` | 같은 질문을 일반 RAG(질문 그대로 검색 → 문장 답변)로도 돌려 나란히 비교 |
| `lib/ui/structure/` | 구조별 화면(개념 지도, 트리, 흐름도, 로드맵, 계획표)과 블록 상세 시트 |
| `lib/ui/maps_tab.dart` | 지도 탭: 저장된 결과 목록 |
| `lib/ui/check_tab.dart` | 점검 탭: 알아요·모르겠어요로 표시한 개념 |
| `lib/ui/settings_page.dart`, `courses_page.dart` | API 키, 내 이수 내역(성적·학기·학점·이수구분) 입력 |
| `lib/ui/search_tab.dart` | 검색 탭: 검색창, 검색 결과 카드 |
| `lib/ui/document_tab.dart` | 자료함 탭: 문서 목록, 이어서 색인, 삭제 |
| `lib/ui/common.dart` | 탭들이 같이 쓰는 위젯(제목, 진행률, 빈 화면) |
| `lib/ui/viewer_page.dart` | PDF 뷰어: 검색 결과의 쪽으로 이동, 검색어 강조 |
| `lib/ui/highlighted_text.dart` | 미리보기에서 일치 부분 강조 |
| `pubspec.yaml` | 패키지 목록 |

## 사용하는 패키지

| 패키지 | 용도 |
|---|---|
| `pdfrx` | PDF 텍스트 추출, 뷰어 |
| `sqlite3`, `sqlite3_flutter_libs` | SQLite |
| `path_provider`, `path` | 저장 경로 처리 |
| `file_picker` | PDF 파일 선택 |
| `crypto` | 파일 해시 (중복 등록 방지) |
| `http` | Claude API 호출 |

## 개발 규칙

- Flutter 버전은 **3.50.1**로 고정합니다(`pubspec.yaml`의 `environment.flutter`, CI도 이 값을 씁니다). 버전이 다르면 `flutter upgrade`로 맞추세요.
- `main`에는 직접 푸시할 수 없습니다. 브랜치를 만들어 PR을 올리고, CI가 통과하면 머지합니다(리뷰 승인은 필수가 아니지만 가능하면 서로 확인해 주세요).
- PR마다 GitHub Actions CI(`.github/workflows/ci.yml`)가 돌고, `Analyze & Test`(포맷·analyze·테스트)와 `Build Android`(디버그 APK 빌드)가 모두 통과해야 머지할 수 있습니다.
- 푸시 전에 로컬에서 CI와 같은 검사를 돌려 보세요.

```
flutter pub get
dart format lib test
flutter analyze
flutter test
```
