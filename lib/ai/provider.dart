// [파일] lib/ai/provider.dart
// [역할] AI 제공자(Anthropic·OpenAI)와 고를 수 있는 모델 목록, 제공자별 클라이언트 생성,
//        API 키가 맞는지 모델 목록 조회로 확인하는 기능을 모아 둔다. 설정 화면과 AppShell이 쓴다.
import 'package:http/http.dart' as http;

import 'claude_client.dart';
import 'openai_client.dart';

/// 제공자가 제공하는 모델 하나. [id]는 API에 보내는 모델 이름.
class AiModel {
  /// [기능] 모델 ID와 화면에 보일 이름으로 모델 항목을 만든다.
  const AiModel(this.id, this.name);

  /// [기능] API 요청에 넣는 모델 ID.
  final String id;

  /// [기능] 설정 화면에 보이는 모델 이름.
  final String name;
}

/// 질문 처리에 쓰는 AI 제공자.
enum AiProvider {
  anthropic('Anthropic', 'Claude', 'anthropic_api_key'),
  openai('OpenAI', 'GPT', 'openai_api_key');

  /// [기능] 표시 이름·모델 계열 이름·키 저장 이름으로 제공자 값을 정의한다.
  const AiProvider(this.label, this.modelName, this.settingKey);

  /// [기능] 화면에 보이는 제공자 이름(예: Anthropic).
  final String label;

  /// [기능] 모델 계열 이름(예: Claude, GPT).
  final String modelName;

  /// 설정 테이블에 키를 저장하는 이름.
  final String settingKey;

  /// 고를 수 있는 모델. 첫 번째가 기본이다.
  /// [기능] 이 제공자에서 고를 수 있는 모델 목록을 돌려준다.
  /// [UI/UX] AI 설정 화면의 모델 선택 목록에 이 순서대로 보인다.
  /// [이전] _AiSettingsPageState.build(), defaultModel, modelById()
  /// [이후] 없음(값만 돌려준다)
  List<AiModel> get models => switch (this) {
    anthropic => const [
      AiModel('claude-haiku-5-5', 'Claude Haiku 5.5'),
      AiModel('claude-opus-5-5', 'Claude Opus 5.5'),
    ],
    openai => const [
      AiModel('gpt-6-luna', 'GPT-6 Luna'),
      AiModel('gpt-6.2-sol', 'GPT-6.2 Sol'),
      AiModel('gpt-6.2-astra', 'GPT-6.2 Astra'),
    ],
  };

  /// [기능] 모델 목록의 첫 번째(기본 모델)를 돌려준다.
  /// [UI/UX] 모델을 따로 고르지 않은 사용자는 이 모델로 질문이 처리된다.
  /// [이전] modelById()
  /// [이후] models
  AiModel get defaultModel => models.first;

  /// 저장된 모델 ID를 목록에서 찾는다. 없거나 옛 값이면 기본 모델.
  /// [기능] 모델 ID로 목록에서 AiModel을 찾고, 없으면 기본 모델을 돌려준다.
  /// [UI/UX] 앱 업데이트로 사라진 옛 모델이 저장돼 있어도 설정 화면·질문이 기본 모델로 동작한다.
  /// [이전] AppStore.modelFor()
  /// [이후] models, defaultModel
  AiModel modelById(String? id) =>
      models.where((m) => m.id == id).firstOrNull ?? defaultModel;

  /// 설정 테이블에 고른 모델을 저장하는 이름.
  /// [기능] 제공자 이름으로 설정 키 문자열(예: anthropic_model)을 만든다.
  /// [UI/UX] 제공자마다 고른 모델이 따로 기억된다.
  /// [이전] AppStore.modelFor(), AppStore.setModel()
  /// [이후] 없음(값만 돌려준다)
  String get modelSettingKey => '${name}_model';

  /// 이 제공자의 키와 고른 모델로 모델 클라이언트를 만든다.
  /// [기능] 제공자에 맞춰 ClaudeClient 또는 OpenAiClient를 API 키·모델 ID로 만들어 돌려준다.
  /// [UI/UX] 설정에서 고른 제공자·모델로 질문·비교·퀴즈가 처리된다.
  /// [이전] AppShell._client()(AppShell.modelFor 기본값 → _AppShellState._modelFor())
  /// [이후] ClaudeClient(), OpenAiClient()
  JsonModel client(String apiKey, String model) => switch (this) {
    anthropic => ClaudeClient(apiKey: apiKey, model: model),
    // 의도 분류도 같은 모델을 써서 고른 모델이 전부 적용되게 한다.
    openai => OpenAiClient(apiKey: apiKey, model: model, fastModel: model),
  };
}

/// 키 검사 결과. [ok]면 저장해도 된다.
class KeyCheck {
  /// [기능] 확인 성공 결과를 만든다(ok = true, 기본 안내 문구).
  const KeyCheck.ok([this.message = '키를 확인했습니다.']) : ok = true;

  /// [기능] 확인 실패 결과를 안내 문구와 함께 만든다(ok = false).
  const KeyCheck.fail(this.message) : ok = false;

  /// [기능] 키를 저장해도 되는지 여부.
  final bool ok;

  /// [기능] 설정 화면에 보여 줄 안내 문구.
  final String message;
}

/// [기능] 키 검사 함수의 형태. 테스트에서 가짜 검사기로 바꿔 끼운다.
typedef KeyVerifier =
    Future<KeyCheck> Function(AiProvider provider, String key);

/// 모델 목록 조회(과금 없음)로 키가 맞는지 확인한다.
/// [기능] 키 형식으로 제공자 혼동을 먼저 걸러 내고, 모델 목록 API를 GET해 상태 코드로 KeyCheck를 만든다.
/// [UI/UX] AI 설정에서 키를 적용할 때 "키를 확인했습니다"/"키가 올바르지 않습니다" 같은 안내가 뜨고,
///        맞는 키만 저장된다.
/// [이전] _AiSettingsPageState._apply()(widget.verify 기본값, AppShell.verifyKey로 전달됨)
/// [이후] http.Client.get(Anthropic·OpenAI /v1/models), KeyCheck.ok(), KeyCheck.fail()
Future<KeyCheck> verifyKey(
  AiProvider provider,
  String key, {
  http.Client? httpClient,
}) async {
  final k = key.trim();
  if (k.isEmpty) return const KeyCheck.fail('키를 입력해 주세요.');
  // 제공자를 잘못 고른 흔한 경우는 요청 없이 알려 준다.
  if (provider == AiProvider.anthropic &&
      k.startsWith('sk-') &&
      !k.startsWith('sk-ant-')) {
    return const KeyCheck.fail('OpenAI 키로 보입니다. 위에서 OpenAI를 선택해 주세요.');
  }
  if (provider == AiProvider.openai && k.startsWith('sk-ant-')) {
    return const KeyCheck.fail('Anthropic 키로 보입니다. 위에서 Anthropic을 선택해 주세요.');
  }

  final (url, headers) = switch (provider) {
    AiProvider.anthropic => (
      Uri.parse('https://api.anthropic.com/v1/models?limit=1'),
      {'x-api-key': k, 'anthropic-version': '2026-10-21'},
    ),
    AiProvider.openai => (
      Uri.parse('https://api.openai.com/v1/models'),
      {'authorization': 'Bearer $k'},
    ),
  };
  final client = httpClient ?? http.Client();
  final http.Response res;
  try {
    res = await client
        .get(url, headers: headers)
        .timeout(const Duration(seconds: 20));
  } on Exception {
    return const KeyCheck.fail('서버에 연결하지 못해 키를 확인하지 못했습니다. 인터넷 연결을 확인해 주세요.');
  } finally {
    if (httpClient == null) client.close();
  }
  return switch (res.statusCode) {
    200 => const KeyCheck.ok(),
    // 권한을 줄인 키는 모델 목록을 못 볼 수 있다. 인증 자체는 통과한 것이다.
    403 => const KeyCheck.ok(
      '키는 맞지만 일부 권한이 제한되어 있습니다. 질문이 실패하면 키 권한을 확인해 주세요.',
    ),
    401 => const KeyCheck.fail('API 키가 올바르지 않습니다. 다시 확인해 주세요.'),
    429 => const KeyCheck.fail('요청이 많아 지금은 확인하지 못했습니다. 잠시 뒤 다시 시도해 주세요.'),
    >= 500 => KeyCheck.fail('${provider.label} 서버에 문제가 있어 확인하지 못했습니다.'),
    _ => KeyCheck.fail('키를 확인하지 못했습니다 (${res.statusCode}).'),
  };
}
