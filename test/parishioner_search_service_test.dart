import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:parishrecord/services/parishioner_search_service.dart';

void main() {
  test('parse reads id, displayName and email', () {
    final list = ParishionerSearchService.parse(
      '[{"id":"u1","displayName":"Maria Santos","email":"maria@example.com"}]',
    );
    expect(list, hasLength(1));
    expect(list.first.id, 'u1');
    expect(list.first.displayName, 'Maria Santos');
    expect(list.first.email, 'maria@example.com');
    expect(list.first.label, 'Maria Santos');
  });

  test('label falls back to email when the name is empty', () {
    final list = ParishionerSearchService.parse(
      '[{"id":"u2","displayName":"","email":"x@example.com"}]',
    );
    expect(list.first.label, 'x@example.com');
  });

  test('short query returns empty without calling the backend', () async {
    var called = false;
    final service = ParishionerSearchService(
      client: MockClient((_) async {
        called = true;
        return http.Response('[]', 200);
      }),
      idToken: () async => 'tok',
    );
    expect(await service.search(' m '), isEmpty);
    expect(called, isFalse);
  });

  test('sends the bearer token and query, returns matches', () async {
    late http.Request seen;
    final service = ParishionerSearchService(
      client: MockClient((req) async {
        seen = req;
        return http.Response(
          '[{"id":"u1","displayName":"Maria","email":"m@x.com"}]',
          200,
        );
      }),
      idToken: () async => 'tok',
    );
    final result = await service.search('mar');
    expect(seen.headers['Authorization'], 'Bearer tok');
    expect(seen.url.path, endsWith('/api/finance/parishioners'));
    expect(seen.url.queryParameters['q'], 'mar');
    expect(result.single.id, 'u1');
  });

  test('non-200 throws', () async {
    final service = ParishionerSearchService(
      client: MockClient((_) async => http.Response('{"error":"x"}', 500)),
      idToken: () async => 'tok',
    );
    expect(service.search('mar'), throwsA(isA<Exception>()));
  });

  test('non-200 carries the backend error message', () async {
    final service = ParishionerSearchService(
      client: MockClient((_) async => http.Response(
            '{"error":"Firestore\'s daily read limit has been reached."}',
            503,
          )),
      idToken: () async => 'tok',
    );
    expect(
      service.search('mar'),
      throwsA(isA<ParishionerSearchException>()
          .having((e) => e.statusCode, 'statusCode', 503)
          .having((e) => e.message, 'message', contains('daily read limit'))),
    );
  });

  test('non-JSON error body falls back to a generic message', () async {
    final service = ParishionerSearchService(
      client: MockClient((_) async => http.Response('<html>502</html>', 502)),
      idToken: () async => 'tok',
    );
    expect(
      service.search('mar'),
      throwsA(isA<ParishionerSearchException>()
          .having((e) => e.message, 'message', "Couldn't search accounts")),
    );
  });
}
