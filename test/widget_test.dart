import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/auth.dart';
import 'package:perfex_mobile/core/session.dart';

void main() {
  test('server discovery requires HTTPS', () {
    expect(serverUri('crm.example.com/').toString(), 'https://crm.example.com');
    expect(() => serverUri('http://crm.example.com'), throwsFormatException);
  });

  testWidgets('connection screen asks for the CRM server', (tester) async {
    final session = Session()..stage = Stage.connect;
    await tester.pumpWidget(MaterialApp(home: AuthScreen(session)));
    expect(find.text('CRM server URL'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
  });
}
