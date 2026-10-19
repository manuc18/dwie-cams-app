import 'dart:convert';
import 'dart:io';

import 'package:dwie_cams_app/app/app_runtime.dart';
import 'package:dwie_cams_app/storage/secure_key_store.dart';
import 'package:dwie_cams_app/study/study_models.dart';
import 'package:dwie_cams_app/sync/pairing_client.dart';
import 'package:dwie_cams_app/sync/pairing_store.dart';
import 'package:flutter_test/flutter_test.dart';

final enrollment = Enrollment(
  participantId: 'DWIE-P001',
  labDate: DateTime(2026, 12, 8),
  protocolVersion: '1.4',
  deploymentId: '11111111-1111-4111-8111-111111111111',
  enrolledAt: DateTime.utc(2026, 12, 1),
);

void main() {
  test('synthetic opt-in is limited to loopback local tests', () {
    expect(createConfiguredPairingClient(), isNull);
    expect(
      createConfiguredPairingClient(endpoint: 'https://synthetic.example'),
      isNull,
    );
    expect(
      createConfiguredPairingClient(
        endpoint: 'https://synthetic.example',
        syntheticEnabled: true,
      ),
      isNull,
    );
    expect(
      createConfiguredPairingClient(
        endpoint: 'http://127.0.0.1:4000',
        syntheticEnabled: true,
      ),
      isNotNull,
    );
  });

  test(
    'only HTTPS or explicitly enabled loopback HTTP can receive pairing codes',
    () {
      final store = PairingStore(MemorySecureKeyStore());
      for (final endpoint in [
        'http://example.com',
        'https://user:pass@example.com',
        'https://example.com?token=secret',
        'https://example.com#fragment',
      ]) {
        expect(
          () => PairingClient(endpoint: Uri.parse(endpoint), store: store),
          throwsArgumentError,
        );
      }
      expect(
        () => PairingClient(
          endpoint: Uri.parse('http://localhost:8080'),
          store: store,
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'pairing binds existing phone identity and persists only returned upload token',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      Map<String, dynamic>? body;
      server.listen((request) async {
        expect(request.uri.path, '/v1/pairings');
        expect(request.method, 'POST');
        expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
        body =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        request.response.statusCode = 201;
        request.response.write(
          jsonEncode({
            'token': 'opaque-upload-token',
            'deployment_id': enrollment.deploymentId,
            'participant_id': enrollment.participantId,
            'lab_date': '2026-12-08',
          }),
        );
        await request.response.close();
      });
      final keys = MemorySecureKeyStore();
      final client = createConfiguredPairingClient(
        endpoint: 'http://127.0.0.1:${server.port}',
        store: PairingStore(keys),
        syntheticEnabled: true,
      )!;
      await client.pair(code: 'one-time-code', enrollment: enrollment);
      expect(body, {
        'code': 'one-time-code',
        'participant_id': 'DWIE-P001',
        'lab_date': '2026-12-08',
        'deployment_id': enrollment.deploymentId,
      });
      final saved = await PairingStore(keys).load();
      expect(saved!.deploymentId, enrollment.deploymentId);
      expect(saved.token, 'opaque-upload-token');
      expect(keys.debugValues.values.join(), isNot(contains('one-time-code')));
    },
  );

  for (final status in [400, 401, 409, 429, 500, 302]) {
    test(
      'HTTP $status preserves pairing and never exposes server response',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((request) async {
          await request.drain<void>();
          request.response.statusCode = status;
          request.response.headers.set('location', 'http://127.0.0.1:1/stolen');
          request.response.write('private server error');
          await request.response.close();
        });
        final store = PairingStore(MemorySecureKeyStore());
        await store.save(
          PairingState(
            endpoint: Uri.parse('https://old.example'),
            deploymentId: enrollment.deploymentId,
            token: 'existing',
          ),
        );
        final client = PairingClient(
          endpoint: Uri.parse('http://127.0.0.1:${server.port}'),
          store: store,
          allowInsecureLocalhost: true,
        );
        await expectLater(
          client.pair(code: 'bad-code', enrollment: enrollment),
          throwsA(
            isA<PairingException>().having(
              (e) => e.toString(),
              'safe message',
              isNot(contains('private server error')),
            ),
          ),
        );
        expect((await store.load())!.token, 'existing');
      },
    );
  }

  test(
    'wrong deployment response never replaces a stored credential',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        await request.drain<void>();
        request.response.statusCode = 201;
        request.response.write(
          jsonEncode({
            'token': 'wrong',
            'deployment_id': 'other',
            'participant_id': enrollment.participantId,
            'lab_date': '2026-12-08',
          }),
        );
        await request.response.close();
      });
      final store = PairingStore(MemorySecureKeyStore());
      await expectLater(
        PairingClient(
          endpoint: Uri.parse('http://127.0.0.1:${server.port}'),
          store: store,
          allowInsecureLocalhost: true,
        ).pair(code: 'code', enrollment: enrollment),
        throwsA(isA<PairingException>()),
      );
      expect(await store.load(), isNull);
    },
  );
}
