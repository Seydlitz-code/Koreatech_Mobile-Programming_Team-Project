import 'package:http/http.dart' as http;

import 'claude_client.dart';
import 'openai_client.dart';

/// 질문 처리에 쓰는 AI 제공자.
enum AiProvider {
  anthropic('Anthropic', 'Claude', 'anthropic_api_key'),
  openai('OpenAI', 'GPT', 'openai_api_key');

  const AiProvider(this.label, this.modelName, this.settingKey);
  final String label;
  final String modelName;

  /// 설정 테이블에 키를 저장하는 이름.
  final String settingKey;

  /// 이 제공자의 키로 모델 클라이언트를 만든다.
  JsonModel client(String apiKey) => switch (this) {
    anthropic => ClaudeClient(apiKey: apiKey),
    openai => OpenAiClient(apiKey: apiKey),
  };
}

/// 키 검사 결과. [ok]면 저장해도 된다.
class KeyCheck {
  const KeyCheck.ok([this.message = '키를 확인했습니다.']) : ok = true;
  const KeyCheck.fail(this.message) : ok = false;

  final bool ok;
  final String message;
}

typedef KeyVerifier =
    Future<KeyCheck> Function(AiProvider provider, String key);

/// 모델 목록 조회(과금 없음)로 키가 맞는지 확인한다.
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
