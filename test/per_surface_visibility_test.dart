import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/core/module_visibility.dart';

void main() {
  Map<String, dynamic> buildModule(
    String key, {
    bool enabled = true,
    bool hiddenEverywhere = false,
    List<String> hiddenSurfaces = const [],
  }) {
    return {
      'key': key,
      'label': key[0].toUpperCase() + key.substring(1),
      'enabled': enabled,
      'hidden_everywhere': hiddenEverywhere,
      'hidden_surfaces': hiddenSurfaces,
      'locked': false,
      'sections': {
        'bottomBar':
            !hiddenEverywhere && !hiddenSurfaces.contains('bottom_bar'),
        'more': !hiddenEverywhere && !hiddenSurfaces.contains('more'),
        'dashboard': !hiddenEverywhere && !hiddenSurfaces.contains('dashboard'),
        'quickCreate':
            !hiddenEverywhere && !hiddenSurfaces.contains('quick_create'),
        'search': !hiddenEverywhere && !hiddenSurfaces.contains('search'),
        'relatedTabs':
            !hiddenEverywhere && !hiddenSurfaces.contains('related_tabs'),
        'notifications':
            !hiddenEverywhere && !hiddenSurfaces.contains('notifications'),
        'ai': !hiddenEverywhere && !hiddenSurfaces.contains('ai_assistant'),
      },
    };
  }

  test('bottom_bar only hidden keeps module openable and visible in More', () {
    final vis = ModuleVisibility.fromSessionData(
      bootstrap: {
        'show_settings_menu': true,
        'modules': [
          buildModule('settings', hiddenSurfaces: ['bottom_bar']),
          buildModule('leads'),
        ],
        'bottom_bar': [
          buildModule('settings', hiddenSurfaces: ['bottom_bar']),
          buildModule('leads'),
        ],
      },
    );

    expect(vis.isHiddenEverywhere('settings'), isFalse);
    expect(vis.canOpenModule('settings'), isTrue);
    expect(vis.isHiddenIn('settings', MobileSurface.bottomBar), isTrue);
    expect(vis.isHiddenIn('settings', MobileSurface.more), isFalse);
    expect(vis.settingsVisible, isTrue);
    expect(vis.bottomBarModules().any((m) => m.key == 'settings'), isFalse);
    expect(vis.bottomBarModules().any((m) => m.key == 'leads'), isTrue);
  });

  test('more only hidden hides from More but keeps other surfaces open', () {
    final vis = ModuleVisibility.fromSessionData(
      bootstrap: {
        'modules': [
          buildModule('invoices', hiddenSurfaces: ['more']),
        ],
      },
    );

    expect(vis.isHiddenEverywhere('invoices'), isFalse);
    expect(vis.canOpenModule('invoices'), isTrue);
    expect(vis.isHiddenIn('invoices', MobileSurface.more), isTrue);
    expect(vis.isHiddenIn('invoices', MobileSurface.search), isFalse);
    expect(vis.isHiddenIn('invoices', MobileSurface.dashboard), isFalse);
    expect(vis.isHiddenIn('invoices', MobileSurface.quickCreate), isFalse);
  });

  test('dashboard, quick_create, or search only hidden scopes strictly', () {
    final vis = ModuleVisibility.fromSessionData(
      bootstrap: {
        'modules': [
          buildModule('deals', hiddenSurfaces: ['dashboard', 'quick_create']),
          buildModule('tasks', hiddenSurfaces: ['search']),
        ],
      },
    );

    expect(vis.canOpenModule('deals'), isTrue);
    expect(vis.isHiddenIn('deals', MobileSurface.dashboard), isTrue);
    expect(vis.isHiddenIn('deals', MobileSurface.quickCreate), isTrue);
    expect(vis.isHiddenIn('deals', MobileSurface.more), isFalse);

    expect(vis.canOpenModule('tasks'), isTrue);
    expect(vis.isHiddenIn('tasks', MobileSurface.search), isTrue);
    expect(vis.isHiddenIn('tasks', MobileSurface.dashboard), isFalse);
  });

  test('everywhere hidden blocks all surfaces and canOpenModule is false', () {
    final vis = ModuleVisibility.fromSessionData(
      bootstrap: {
        'modules': [
          buildModule(
            'expenses',
            enabled: false,
            hiddenEverywhere: true,
            hiddenSurfaces: [
              'bottom_bar',
              'more',
              'dashboard',
              'quick_create',
              'search',
              'related_tabs',
              'notifications',
              'ai_assistant',
            ],
          ),
        ],
      },
    );

    expect(vis.isHiddenEverywhere('expenses'), isTrue);
    expect(vis.canOpenModule('expenses'), isFalse);
    expect(vis.isHiddenIn('expenses', MobileSurface.more), isTrue);
    expect(vis.isHiddenIn('expenses', MobileSurface.bottomBar), isTrue);
    expect(vis.isVisible('expenses', MobileSurface.any), isFalse);
  });
}
