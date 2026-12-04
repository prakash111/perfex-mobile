import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/auth.dart';
import 'package:perfex_mobile/core/session.dart';

void main() {
  test('server discovery requires HTTPS', () {
    expect(serverUri('crm.example.com/').toString(), 'https://crm.example.com');
    expect(() => serverUri('http://crm.example.com'), throwsFormatException);
  });

  test('pasted API URLs preserve the CRM installation path', () {
    expect(
      serverUri('https://crm.example.com/workspace/api').toString(),
      'https://crm.example.com/workspace',
    );
    expect(
      serverUri('crm.example.com/api/flutter/v1/bootstrap/public/').toString(),
      'https://crm.example.com',
    );
  });

  test(
    'discovery sends one API prefix and handles an absent connector',
    () async {
      final session = Session();
      addTearDown(session.dispose);
      session.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            expect(
              options.uri.toString(),
              'https://crm.example.com/api/flutter/v1/bootstrap/public',
            );
            handler.reject(
              DioException.badResponse(
                statusCode: 404,
                requestOptions: options,
                response: Response(requestOptions: options, statusCode: 404),
              ),
            );
          },
        ),
      );

      await expectLater(
        session.connect('crm.example.com/api/'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('Mobile connector unavailable'),
          ),
        ),
      );
    },
  );

  testWidgets('connection screen asks for the CRM server', (tester) async {
    final session = Session()..stage = Stage.connect;
    await tester.pumpWidget(MaterialApp(home: AuthScreen(session)));
    expect(find.text('CRM server URL'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
  });
}
