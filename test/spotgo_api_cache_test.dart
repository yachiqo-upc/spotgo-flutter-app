import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spotgo_mobile_app/data/remote/spotgo_api.dart';

void main() {
  test(
    'shares catalog reads, invalidates on writes and drops signed-out data',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requests = <String>[];
      server.listen((request) async {
        requests.add(
          '${request.method} ${request.headers.value("authorization")}',
        );
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'revision': requests.length}));
        await request.response.close();
      });
      final api = SpotGoApi(Uri.parse('http://127.0.0.1:${server.port}'));
      addTearDown(() async {
        api.dispose();
        await server.close(force: true);
      });
      const path = '/parking-zones';
      const age = Duration(seconds: 30);
      api.setSession({'accessToken': 'admin-a', 'refreshToken': 'refresh-a'});

      final responses = await Future.wait([
        api.object(path, cacheFor: age),
        api.object(path, cacheFor: age),
      ]);
      expect(responses.map((value) => value['revision']), [1, 1]);
      expect((await api.object(path, cacheFor: age))['revision'], 1);
      expect(requests, ['GET Bearer admin-a']);

      await api.object(path, method: 'PUT', body: {});
      expect((await api.object(path, cacheFor: age))['revision'], 3);
      api.clearSession();
      api.setSession({'accessToken': 'admin-b', 'refreshToken': 'refresh-b'});
      expect((await api.object(path, cacheFor: age))['revision'], 4);
      expect(requests.last, 'GET Bearer admin-b');
    },
  );

  test('does not retain failed reads or reuse cached availability', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var requests = 0;
    server.listen((request) async {
      requests++;
      request.response.headers.contentType = ContentType.json;
      if (requests == 1) request.response.statusCode = 503;
      request.response.write(jsonEncode({'revision': requests}));
      await request.response.close();
    });
    final api = SpotGoApi(Uri.parse('http://127.0.0.1:${server.port}'));
    addTearDown(() async {
      api.dispose();
      await server.close(force: true);
    });
    api.setSession({'accessToken': 'admin', 'refreshToken': 'refresh'});
    const path = '/parking-spots/availability';
    await expectLater(
      api.object(path, cacheFor: Duration.zero),
      throwsA(isA<ApiException>()),
    );
    expect((await api.object(path, cacheFor: Duration.zero))['revision'], 2);
    expect((await api.object(path, cacheFor: Duration.zero))['revision'], 3);
  });
}
