import 'dart:convert';

import 'package:http/http.dart' as http;

/// Claude 호출이 실패했을 때. [message]는 사용자에게 그대로 보여 준다.
class ClaudeException implements Exception {
  ClaudeException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 구조화된 JSON 한 개를 돌려받는 호출. 테스트에서 가짜로 바꿔 끼운다.
abstract interface class JsonModel {
  Future<Map<String, Object?>> complete({
    required String system,
    required String user,
    required Map<String, Object?> schema,
    required String effort,
  });
}

/// Messages API(`POST /v1/messages`)를 HTTP로 직접 부른다(Dart 공식 SDK 없음).
///
/// - 모델: claude-opus-5-5, 생각은 항상 켜져 있고 깊이는 effort로 조절
/// - 출력: `output_config.format`(json_schema)으로 스키마에 맞는 JSON만 받음
/// - 거절(refusal) 시 서버 측 fallback을 켜 둔다
class ClaudeClient implements JsonModel {
  ClaudeClient({
    required this.apiKey,
    http.Client? httpClient,
    this.model = 'claude-opus-5-5',
    this.timeout = const Duration(minutes: 4),
  }) : _http = httpClient ?? http.Client();

  final String apiKey;
  final String model;
  final Duration timeout;
  final http.Client _http;

  static final _endpoint = Uri.parse('https://api.anthropic.com/v1/messages');

  @override
  Future<Map<String, Object?>> complete({
    required String system,
    required String user,
    required Map<String, Object?> schema,
    required String effort,
  }) async {
    final body = {
      'model': model,
      'max_tokens': 16000,
      'system': system,
      'messages': [
        {'role': 'user', 'content': user},
      ],
      'output_config': {
        'effort': effort,
        'format': {'type': 'json_schema', 'schema': schema},
      },
      'fallbacks': 'default',
    };

    final http.Response res;
    try {
      res = await _http
          .post(
            _endpoint,
            headers: {
              'content-type': 'application/json',
              'x-api-key': apiKey,
              'anthropic-version': '2026-10-21',
              'anthropic-beta': 'server-side-fallback-2026-07-01',
            },
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on Exception {
      throw ClaudeException('서버에 연결하지 못했습니다. 인터넷 연결을 확인해 주세요.');
    }

    final text = utf8.decode(res.bodyBytes);
    if (res.statusCode != 200) throw ClaudeException(_httpError(res, text));

    final Map<String, Object?> msg;
    try {
      msg = (jsonDecode(text) as Map).cast<String, Object?>();
    } on FormatException {
      throw ClaudeException('응답을 읽지 못했습니다.');
    }
    return parseMessage(msg);
  }

  /// 응답 메시지에서 JSON 본문을 꺼낸다. 순수 함수라 테스트할 수 있다.
  static Map<String, Object?> parseMessage(Map<String, Object?> msg) {
    switch (msg['stop_reason']) {
      case 'refusal':
        throw ClaudeException('이 질문에는 답할 수 없습니다. 질문을 바꿔 보세요.');
      case 'max_tokens':
        throw ClaudeException('답이 너무 길어 중간에 끊겼습니다. 질문 범위를 좁혀 주세요.');
    }
    final buf = StringBuffer();
    for (final b in (msg['content'] as List? ?? const [])) {
      if (b is Map && b['type'] == 'text') buf.write(b['text']);
    }
    try {
      return (jsonDecode(buf.toString()) as Map).cast<String, Object?>();
    } on Object {
      throw ClaudeException('응답 형식이 올바르지 않습니다.');
    }
  }

  static String _httpError(http.Response res, String text) {
    String? detail;
    try {
      final err = (jsonDecode(text) as Map)['error'];
      if (err is Map) detail = err['message'] as String?;
    } on Object {
      // 본문이 JSON이 아니면 상태 코드만 쓴다.
    }
    return switch (res.statusCode) {
      401 => 'API 키가 올바르지 않습니다. 설정에서 확인해 주세요.',
      403 => 'API 키에 이 요청 권한이 없습니다.',
      429 => '요청이 너무 많습니다. 잠시 뒤 다시 시도해 주세요.',
      >= 500 => 'Claude 서버에 문제가 있습니다. 잠시 뒤 다시 시도해 주세요.',
      _ => '요청이 실패했습니다 (${res.statusCode})${detail != null ? ': $detail' : ''}',
    };
  }
}
