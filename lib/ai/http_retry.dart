// [파일] lib/ai/http_retry.dart
// [역할] AI 서버(Anthropic·OpenAI)에 POST 요청을 보내고, 연결 실패나 일시 오류(429, 5xx)면
//        잠깐 기다렸다가 한 번 더 보내는 공용 재시도 함수를 모아 둔다.
import 'package:http/http.dart' as http;

/// 연결 실패나 일시 오류(429, 5xx)면 잠깐 기다렸다가 한 번 더 보낸다.
/// 두 번 다 연결에 실패하면 null을 돌려준다.
/// [기능] URL·헤더·본문을 받아 최대 2번 POST하고 마지막 응답(연결 실패면 null)을 돌려준다.
/// [UI/UX] 순간적인 네트워크 끊김이나 서버 혼잡에도 질문·퀴즈 생성이 바로 실패하지 않게 한다.
/// [이전] ClaudeClient.complete(), OpenAiClient.complete()
/// [이후] _wait(), isTransient(), http.Client.post
Future<http.Response?> postWithRetry(
  http.Client client,
  Uri url, {
  required Map<String, String> headers,
  required String body,
  required Duration timeout,
  required Duration retryDelay,
}) async {
  http.Response? res;
  for (var attempt = 0; attempt < 2; attempt++) {
    if (attempt > 0) await Future<void>.delayed(_wait(res, retryDelay));
    try {
      res = await client
          .post(url, headers: headers, body: body)
          .timeout(timeout);
    } on Exception {
      res = null;
      continue;
    }
    if (!isTransient(res.statusCode)) break;
  }
  return res;
}

/// [기능] HTTP 상태 코드가 다시 보내 볼 만한 일시 오류(429 또는 5xx)인지 true/false로 돌려준다.
/// [UI/UX] 요청 과다·서버 오류 때만 자동 재시도되어, 키 오류 같은 실패는 바로 안내된다.
/// [이전] postWithRetry()
/// [이후] 없음(값만 돌려준다)
bool isTransient(int status) => status == 429 || status >= 500;

/// 서버가 retry-after를 주면 그것(최대 10초), 아니면 [fallback].
/// [기능] 직전 응답의 retry-after 헤더(초)를 읽어 재시도 전 대기 시간을 정한다.
/// [UI/UX] 서버가 요청한 만큼만(최대 10초) 기다려 재시도가 너무 오래 걸리지 않게 한다.
/// [이전] postWithRetry()
/// [이후] 없음(값만 돌려준다)
Duration _wait(http.Response? res, Duration fallback) {
  final after = int.tryParse(res?.headers['retry-after'] ?? '');
  if (after == null) return fallback;
  return Duration(seconds: after.clamp(0, 10));
}
