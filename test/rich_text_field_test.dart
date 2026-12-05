import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/form.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/cache.dart';
import 'package:perfex_mobile/data/repository.dart';
import 'package:perfex_mobile/shared/rich_text_field.dart';
import 'package:perfex_mobile/shared/widgets.dart';

class _MemoryCache implements DeviceCache {
  final store = <String, Object?>{};

  @override
  Future<void> clear() async => store.clear();

  @override
  Future<void> put(String key, Object? data) async {
    if (data == null) {
      store.remove(key);
    } else {
      store[key] = data;
    }
  }

  @override
  Future<Object?> read(String key) async => store[key];
}

class _LeadTestSession extends Session {
  _LeadTestSession({required this.savedLeadRow}) {
    stage = Stage.ready;
    cache = _MemoryCache();
    bootstrap = {
      'currency': 'INR',
      'locale': 'en_IN',
      'staff': {'id': 1, 'name': 'Staff User'},
      'menu': [
        {'name': 'leads', 'label': 'Leads'},
      ],
      'permissions': {
        'leads': {'view_any': true, 'create': true},
      },
      'features': {'reports': false, 'ai': false},
    };
  }

  Json savedLeadRow;
  final List<({String path, String method, Json? data})> requests = [];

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
    requests.add((path: path, method: method, data: data));

    if (path == 'resources/leads/fields') {
      return [
        {
          'attribute': 'first_name',
          'label': 'First name',
          'type': 'string',
          'required': true,
        },
        {
          'attribute': 'last_name',
          'label': 'Last name',
          'type': 'string',
          'required': false,
        },
        {
          'attribute': 'lead_status_id',
          'label': 'Status',
          'type': 'reference',
          'required': true,
          'options': [
            {'value': 1, 'label': 'New'},
          ],
        },
        {
          'attribute': 'description',
          'label': 'Description',
          'type': 'text',
          'required': false,
          'format': 'html',
        },
      ];
    }

    if (path == 'resources/leads' && method == 'POST') {
      savedLeadRow = {'id': 99, ...?data};
      return savedLeadRow;
    }

    if (path.startsWith('resources/leads/') &&
        (method == 'PUT' || method == 'PATCH')) {
      savedLeadRow = {...savedLeadRow, ...?data};
      return savedLeadRow;
    }

    return <String, dynamic>{};
  }
}

void main() {
  test(
    'converter unit tests: doc JSON loads as "test", legacy inputs work, saves real object, preserves unsupported nodes',
    () {
      // 1. Exact bug payload loads as "test"
      const rawDoc = {
        'type': 'doc',
        'content': [
          {
            'type': 'paragraph',
            'content': [
              {'text': 'test', 'type': 'text'},
            ],
          },
        ],
      };
      expect(RichTextDocument.toEditableText(rawDoc), 'test');
      expect(RichTextDocument.toPlainText(rawDoc), 'test');
      expect(display(rawDoc), 'test');

      // 2. Empty/null values load empty and serialize to null
      expect(RichTextDocument.toEditableText(null), '');
      expect(RichTextDocument.toEditableText(''), '');
      expect(RichTextDocument.toDocument('   '), isNull);

      // 3. Plain text and HTML legacy inputs load cleanly
      expect(
        RichTextDocument.toEditableText('Line one\nLine two'),
        'Line one\nLine two',
      );
      expect(
        RichTextDocument.toEditableText(
          '<p>Hello <strong>world</strong><br>Next line</p>',
        ),
        'Hello **world**\nNext line',
      );

      // 4. Saving produces exact ProseMirror object (never escaped/double-encoded string)
      final saved = RichTextDocument.toDocument('Hello world');
      expect(saved, isA<Map<String, dynamic>>());
      expect(saved!['type'], 'doc');
      expect(saved['content'], [
        {
          'type': 'paragraph',
          'content': [
            {'type': 'text', 'text': 'Hello world'},
          ],
        },
      ]);

      // 5. Unsupported nodes (tables, images, mentions) and attrs survive round-trip
      final webDoc = <String, dynamic>{
        'type': 'doc',
        'attrs': {'theme': 'editorial'},
        'content': [
          {
            'type': 'paragraph',
            'content': [
              {'type': 'text', 'text': 'Intro for '},
              {
                'type': 'mention',
                'attrs': {'id': 7, 'label': 'Alice'},
              },
            ],
          },
          {
            'type': 'table',
            'content': [
              {
                'type': 'tableRow',
                'content': [
                  {
                    'type': 'tableCell',
                    'content': [
                      {
                        'type': 'paragraph',
                        'content': [
                          {'type': 'text', 'text': 'Cell A'},
                        ],
                      },
                    ],
                  },
                ],
              },
            ],
          },
          {
            'type': 'image',
            'attrs': {'src': 'https://cdn.example.test/photo.png'},
          },
        ],
      };

      final editable = RichTextDocument.toEditableText(webDoc);
      expect(editable, 'Intro for @Alice');
      expect(RichTextDocument.unsupportedNodeLabels(webDoc), [
        'tables',
        'images',
      ]);

      final roundTripped = RichTextDocument.toDocument(
        'Updated note for @Alice',
        original: webDoc,
      );
      expect(roundTripped, isNotNull);
      expect(roundTripped!['attrs'], {'theme': 'editorial'});
      final nodes = roundTripped['content'] as List;
      expect((nodes[0] as Map)['type'], 'paragraph');
      expect(
        ((nodes[0] as Map)['content'] as List)
            .where((n) => (n as Map)['type'] == 'mention')
            .length,
        1,
      );
      expect(nodes.any((n) => (n as Map)['type'] == 'table'), isTrue);
      expect(nodes.any((n) => (n as Map)['type'] == 'image'), isTrue);

      // 6. Plain-text fields without format: html or doc JSON are NOT converted
      expect(
        RichTextDocument.isRichTextField({
          'attribute': 'customer_notes',
          'type': 'text',
        }, 'Pay in 15 days'),
        isFalse,
      );
    },
  );

  testWidgets(
    'lead Description shows "test" instead of raw JSON, and editing saves real doc object',
    (tester) async {
      final initialDoc = {
        'type': 'doc',
        'content': [
          {
            'type': 'paragraph',
            'content': [
              {'text': 'test', 'type': 'text'},
            ],
          },
        ],
      };
      final session = _LeadTestSession(
        savedLeadRow: {
          'id': 12,
          'first_name': 'Ravi',
          'last_name': 'Kumar',
          'lead_status_id': 1,
          'description': initialDoc,
        },
      );
      final repo = GenericResourceRepository(CrmRepository(session), 'leads');
      final fields = (await session.call('resources/leads/fields') as List)
          .cast<Json>();

      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: RecordForm(
            repo,
            fields,
            session.savedLeadRow,
            resourceLabel: 'Lead',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Description field displays "test" and NEVER raw JSON
      expect(find.text('test'), findsOneWidget);
      expect(find.textContaining('{"type":"doc"'), findsNothing);
      expect(find.byType(RichTextField), findsOneWidget);

      // Edit Description and Save -> sends real ProseMirror doc object
      final descField = find.descendant(
        of: find.byType(RichTextField),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(descField, 'Updated **bold** note');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final updateCall = session.requests.lastWhere((r) => r.method != 'GET');
      expect(updateCall.data!['description'], isA<Map>());
      expect(updateCall.data!['description']['type'], 'doc');
      expect(updateCall.data!['description']['content'], [
        {
          'type': 'paragraph',
          'content': [
            {'type': 'text', 'text': 'Updated '},
            {
              'type': 'text',
              'text': 'bold',
              'marks': [
                {'type': 'bold'},
              ],
            },
            {'type': 'text', 'text': ' note'},
          ],
        },
      ]);
    },
  );

  testWidgets(
    'Integration: editing only first_name on a web-formatted lead leaves rich description unchanged',
    (tester) async {
      final webDoc = <String, dynamic>{
        'type': 'doc',
        'content': [
          {
            'type': 'heading',
            'attrs': {'level': 2},
            'content': [
              {'type': 'text', 'text': 'Enterprise Scope'},
            ],
          },
          {
            'type': 'paragraph',
            'content': [
              {
                'type': 'text',
                'text': 'Important client',
                'marks': [
                  {'type': 'bold'},
                ],
              },
            ],
          },
          {
            'type': 'table',
            'content': [
              {
                'type': 'tableRow',
                'content': [
                  {
                    'type': 'tableCell',
                    'content': [
                      {
                        'type': 'paragraph',
                        'content': [
                          {'type': 'text', 'text': 'SLA 99.9%'},
                        ],
                      },
                    ],
                  },
                ],
              },
            ],
          },
        ],
      };

      final session = _LeadTestSession(
        savedLeadRow: {
          'id': 25,
          'first_name': 'Asha',
          'last_name': 'Patel',
          'lead_status_id': 1,
          'description': webDoc,
        },
      );
      final repo = GenericResourceRepository(CrmRepository(session), 'leads');
      final fields = (await session.call('resources/leads/fields') as List)
          .cast<Json>();

      // First verify detail view shows formatted rich text without raw JSON
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: Scaffold(
            body: RecordDetail(
              resource: 'leads',
              row: session.savedLeadRow,
              onEdit: () {},
              onReload: () {},
              session: session,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(RichTextView), findsOneWidget);
      expect(find.textContaining('Enterprise Scope'), findsOneWidget);
      expect(find.textContaining('Important client'), findsOneWidget);

      // Open Edit Lead form, change ONLY first_name, and Save
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: RecordForm(
            repo,
            fields,
            session.savedLeadRow,
            resourceLabel: 'Lead',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Preserves tables added on the web.'), findsOneWidget);

      final firstNameInput = find.widgetWithText(TextFormField, 'Asha');
      await tester.enterText(firstNameInput, 'Ananya');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final updateCall = session.requests.lastWhere((r) => r.method != 'GET');
      expect(updateCall.data!['first_name'], 'Ananya');
      expect(updateCall.data!.containsKey('description'), isFalse);
      expect(session.savedLeadRow['description'], equals(webDoc));
    },
  );
}
