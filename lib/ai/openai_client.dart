import 'dart:convert';

import 'package:http/http.dart' as http;

import 'claude_client.dart';
import 'http_retry.dart';

/// OpenAI Chat Completions API(`POST /v1/chat/completions`)를 HTTP로 부른다.
///
/// - 모델: 구조화는 [model], 의도 분류([fast])는 [fastModel]
/// - 출력: `response_format`(json_schema, strict)으로 스키마에 맞는 JSON만 받음
/// - 생각 깊이는 `reasoning_effort`로 조절
/// - 연결 실패, 429, 5xx는 잠깐 기다렸다가 한 번 더 시도한다
class OpenAiClient implements JsonModel {
  OpenAiClient({
    required this.apiKey,
    http.Client? httpClient,
    this.model = 'gpt-5',
    this.fastModel = 'gpt-5-mini',
    this.timeout = const Duration(minutes: 4),
    this.retryDelay = const Duration(seconds: 2),
  }) : _http = httpClient ?? http.Client();

  final String apiKey;
  final String model;
  final String fastModel;
  final Duration timeout;
  final Duration retryDelay;
  final http.Client _http;

  static final _endpoint = Uri.parse(
    'https://api.openai.com/v1/chat/completions',
  );

  @override
  Future<Map<String, Object?>> complete({
    required String system,
    required String user,
    required Map<String, Object?> schema,
    required String effort,
    bool fast = false,
  }) async {
    final body = jsonEncode({
      'model': fast ? fastModel : model,
      'max_completion_tokens': 16000,
      'reasoning_effort': effort,
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': user},
      ],
      'response_format': {
        'type': 'json_schema',
        'json_schema': {'name': 'result', 'strict': true, 'schema': schema},
      },
    });
    final res = await postWithRetry(
      _http,
      _endpoint,
      headers: {
        'content-type': 'application/json',
        'authorization': 'Bearer $apiKey',
      },
      body: body,
      timeout: timeout,
      retryDelay: retryDelay,
    );
    if (res == null) {
      throw ClaudeException(
        '서버에 연결하지 못했습니다. 인터넷 연결을 확인해 주세요.',
        connection: true,
      );
    }

    final text = utf8.decode(res.bodyBytes);
    if (res.statusCode != 200) throw ClaudeException(_httpError(res, text));

    final Map<String, Object?> msg;
    try {
      msg = (jsonDecode(text) as Map).cast<String, Object?>();
    } on FormatException {
      throw ClaudeException('응답을 읽지 못했습니다.');
    }
    return parseCompletion(msg);
  }

  /// 응답에서 JSON 본문을 꺼낸다. 순수 함수라 테스트할 수 있다.
  static Map<String, Object?> parseCompletion(Map<String, Object?> res) {
    final choices = res['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) {
      throw ClaudeException('응답 형식이 올바르지 않습니다.');
    }
    final choice = choices.first as Map;
    final message = choice['message'];
    if (message is Map && message['refusal'] != null) {
      throw ClaudeException('이 질문에는 답할 수 없습니다. 질문을 바꿔 보세요.');
    }
    if (choice['finish_reason'] == 'length') {
      throw ClaudeException('답이 너무 길어 중간에 끊겼습니다. 질문 범위를 좁혀 주세요.');
    }
    try {
      final content = (message as Map)['content'] as String;
      return (jsonDecode(content) as Map).cast<String, Object?>();
    } on Object {
      throw ClaudeException('응답 형식이 올바르지 않습니다.');
    }
  }

  static String _httpError(http.Response res, String text) {
    String? detail;
    String? code;
    try {
      final err = (jsonDecode(text) as Map)['error'];
      if (err is Map) {
        detail = err['message'] as String?;
        code = err['code'] as String?;
      }
    } on Object {
      // 본문이 JSON이 아니면 상태 코드만 쓴다.
    }
    return switch (res.statusCode) {
      401 => 'API 키가 올바르지 않습니다. 설정에서 확인해 주세요.',
      403 => 'API 키에 이 요청 권한이 없습니다.',
      429 when code == 'insufficient_quota' =>
        'OpenAI 크레딧이 부족합니다. 키의 사용 한도를 확인해 주세요.',
      429 => '요청이 너무 많습니다. 잠시 뒤 다시 시도해 주세요.',
      >= 500 => 'OpenAI 서버에 문제가 있습니다. 잠시 뒤 다시 시도해 주세요.',
      _ => '요청이 실패했습니다 (${res.statusCode})${detail != null ? ': $detail' : ''}',
    };
  }
}
