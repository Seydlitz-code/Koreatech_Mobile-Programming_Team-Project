import 'package:http/http.dart' as http;

/// 연결 실패나 일시 오류(429, 5xx)면 잠깐 기다렸다가 한 번 더 보낸다.
/// 두 번 다 연결에 실패하면 null을 돌려준다.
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

bool isTransient(int status) => status == 429 || status >= 500;

/// 서버가 retry-after를 주면 그것(최대 10초), 아니면 [fallback].
Duration _wait(http.Response? res, Duration fallback) {
  final after = int.tryParse(res?.headers['retry-after'] ?? '');
  if (after == null) return fallback;
  return Duration(seconds: after.clamp(0, 10));
}
