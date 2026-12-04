import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/contact.dart';
import 'package:perfex_mobile/app/form.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/repository.dart';
import 'package:perfex_mobile/shared/record_inputs.dart';

void main() {
  test('contact payload keeps the CRM field names and primitive values', () {
    final fields = <Json>[
      {'attribute': 'first_name', 'type': 'string'},
      {
        'attribute': 'tags',
        'type': 'list',
        'items': {'type': 'reference'},
      },
      {'attribute': 'user_id', 'type': 'reference'},
      {
        'attribute': 'companies',
        'type': 'list',
        'items': {'type': 'reference'},
      },
      {'attribute': 'country', 'type': 'string', 'format': 'country'},
      {'attribute': 'postal_code', 'type': 'string'},
    ];
    expect(
      schemaValues(fields, {
        'first_name': 'Asha',
        'tags': [
          {'id': 4, 'name': 'VIP'},
          '',
          ' Partner ',
          {},
          '4',
          0,
        ],
        'user_id': {'id': 1, 'name': 'Owner'},
        'companies': [
          {'value': 9, 'label': 'Acme'},
        ],
        'country': {'value': 'IN', 'label': 'India'},
        'postal_code': '010001',
      }),
      {
        'first_name': 'Asha',
        'tags': [4, 'Partner'],
        'user_id': 1,
        'companies': [9],
        'country': 'IN',
        'postal_code': '010001',
      },
    );
    expect(schemaValues(fields, {'tags': []}), {'tags': []});
  });

  testWidgets(
    'tag input adds a matching ID, creates a name and removes a tag',
    (tester) async {
      var tags = <Object>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => TagInput(
                values: tags,
                options: const [
                  {'value': 7, 'label': 'VIP'},
                ],
                onChanged: (items) => setState(() => tags = items),
              ),
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'vi');
      await tester.pump();
      await tester.tap(find.widgetWithText(ActionChip, 'VIP'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Partner');
      await tester.pump();
      await tester.tap(find.text('Create “Partner”'));
      await tester.pump();
      expect(tags, [7, 'Partner']);
      await tester.tap(find.byTooltip('Remove VIP'));
      await tester.pump();
      expect(tags, ['Partner']);
    },
  );

  testWidgets(
    'country search finds a calling code and marks the current country',
    (tester) async {
      const india = {'value': 'IN', 'label': 'India', 'dial_code': '+91'};
      const ireland = {'value': 'IE', 'label': 'Ireland', 'dial_code': '+353'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SearchRecordSheet(
              title: 'Select country',
              selected: 'IN',
              load: (query) async => [
                india,
                ireland,
              ].where((item) => matchesOption(item, query)).toList(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check), findsOneWidget);
      await tester.enterText(find.byType(TextField), '91');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('India'), findsOneWidget);
      expect(find.text('Ireland'), findsNothing);
      expect(matchesOption(india, 'IN'), isTrue);
    },
  );

  testWidgets('owner picker debounces queries and uses the users API', (
    tester,
  ) async {
    final session = ContactFixture();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SearchRecordSheet(
            title: 'Select owner',
            load: (term) =>
                searchRecords(CrmRepository(session), 'users', term),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    session.calls.clear();
    await tester.enterText(find.byType(TextField), 'as');
    await tester.pump(const Duration(milliseconds: 150));
    await tester.enterText(find.byType(TextField), 'asha');
    await tester.pump(const Duration(milliseconds: 299));
    expect(session.calls, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(session.calls, ['users:asha']);
    expect(find.text('Asha Sharma'), findsOneWidget);
  });

  testWidgets('date picker uses the account timezone and has a clear action', (
    tester,
  ) async {
    expect(
      datePayload(
        DateTime(2026, 5, 1),
        const TimeOfDay(hour: 9, minute: 0),
        'Asia/Kolkata',
      ),
      '2026-05-01T03:30:00.000Z',
    );
    expect(
      datePayload(DateTime(2026, 5, 1), null, 'Asia/Kolkata'),
      '2026-05-01',
    );
    String? date;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                date = await pickRecordDate(
                  context,
                  title: 'Next follow-up',
                  time: true,
                  zone: 'Asia/Kolkata',
                  value: '2026-05-01T03:30:00.000Z',
                );
              },
              child: const Text('Pick'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Pick'));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    expect(find.text('Tomorrow'), findsOneWidget);
    await tester.tap(find.text('Set date'));
    await tester.pumpAndSettle();
    expect(date, '2026-05-01T03:30:00.000Z');
    await tester.tap(find.text('Pick'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(date, '');
  });

  testWidgets(
    'contact tabs use independent API bindings for the same contact',
    (tester) async {
      tester.view.physicalSize = const Size(760, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final session = ContactFixture();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ContactDetail(
              id: '17',
              api: CrmRepository(session),
              edit: (_, _) async {},
              create: (_, _) async {},
              open: (_, _) {},
              deleted: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Asha Contact'), findsWidgets);
      expect(find.text('Paid this year (INR)'), findsOneWidget);
      expect(session.calls, contains('flutter/v1/contacts/17/tabs/companies:'));
      for (final (tab, section) in [
        ('Tasks', 'tasks'),
        ('Sales', 'deals'),
        ('Billing', 'invoices'),
        ('Support', 'tickets'),
        ('Files', 'files'),
        ('Conversations', 'conversations'),
      ]) {
        await tester.ensureVisible(find.widgetWithText(ChoiceChip, tab));
        await tester.tap(find.widgetWithText(ChoiceChip, tab));
        await tester.pumpAndSettle();
        expect(find.text('Loaded $section'), findsWidgets);
        expect(
          session.calls,
          contains('flutter/v1/contacts/17/tabs/$section:'),
        );
      }
    },
  );
}

class ContactFixture extends Session {
  final calls = <String>[];

  @override
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Json? data,
    Json? query,
    bool auth = true,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    calls.add('$path:${query?['search'] ?? ''}');
    if (path == 'users') {
      return {
        'data': [
          {'id': 3, 'name': 'Asha Sharma', 'email': 'asha@example.test'},
        ],
      };
    }
    if (path == 'flutter/v1/contacts/17') {
      return {
        'record': {
          'id': 17,
          'name': 'Asha Contact',
          'email': 'contact@example.test',
        },
        'name': 'Asha Contact',
        'currency': 'INR',
        'companies': true,
        'stats': {
          'outstanding': '₹100',
          'paid': '₹300',
          'deals': '₹900',
          'tickets': '2',
        },
        'tabs': [
          'overview',
          'tasks',
          'sales',
          'billing',
          'support',
          'files',
          'conversations',
        ],
      };
    }
    if (path.startsWith('flutter/v1/contacts/17/tabs/')) {
      return {
        'data': [
          {'id': 1, 'title': 'Loaded ${path.split('/').last}'},
        ],
        'has_more': false,
      };
    }
    throw StateError('Unexpected path: $path');
  }
}
