// [파일] lib/ai/openai_client.dart
// [역할] OpenAI Chat Completions API를 HTTP로 불러 스키마에 맞는 JSON을 받아 오는 클라이언트.
//        JsonModel을 구현해 Claude 대신 끼워 쓸 수 있다.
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
  /// [기능] API 키와 모델·시간 제한 설정으로 클라이언트를 만든다. httpClient를 안 주면 새로 만든다.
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

  /// [기능] Chat Completions 요청 본문(모델, 메시지, reasoning_effort, json_schema 형식)을 만들어 POST하고,
  ///        연결 실패·HTTP 오류는 ClaudeException으로 바꾸며 성공 응답은 JSON 맵으로 꺼내 돌려준다.
  /// [UI/UX] OpenAI를 고른 사용자의 질문·비교·퀴즈 생성 결과를 받아 오고, 실패하면 이유를 한국어로 알린다.
  /// [이전] StructuredSearch.run(), StructuredSearch.rerank(), StructuredSearch.runBaseline(),
  ///      QuizMaker._make()(JsonModel.complete로 호출)
  /// [이후] postWithRetry(), _httpError(), parseCompletion()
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
  /// [기능] 첫 choice의 refusal·finish_reason(length)을 검사해 예외를 던지고, message.content를 JSON 맵으로 디코드한다.
  /// [UI/UX] 답할 수 없는 질문이나 너무 긴 답일 때 "질문을 바꿔 보세요" 같은 안내가 뜨게 한다.
  /// [이전] complete()
  /// [이후] 없음(값만 돌려준다, 실패 시 ClaudeException)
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

  /// [기능] 실패한 HTTP 응답의 상태 코드와 본문의 error.code·message로 사용자용 한국어 오류 문구를 만든다.
  /// [UI/UX] 키 오류·크레딧 부족(insufficient_quota)·요청 과다·서버 장애를 구분한 안내가 뜬다.
  /// [이전] complete()
  /// [이후] 없음(값만 돌려준다)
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
