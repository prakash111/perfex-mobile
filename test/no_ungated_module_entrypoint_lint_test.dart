import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Static ModuleVisibility Entry-Point Lint', () {
    test('every module surface consults ModuleVisibility or visibility gate', () {
      const gatedFiles = <String, String>{
        'lib/app/navigation.dart': 'bottomBarModules',
        'lib/app/dashboard.dart': 'moduleVisibility',
        'lib/app/dashboard_widgets.dart': 'module_hidden_in_mobile',
        'lib/app/workspace.dart': 'moduleVisibility',
        'lib/app/workspace_tools.dart': 'moduleVisibility',
        'lib/app/contact.dart': 'moduleVisibility',
        'lib/app/quote_wizard_screen.dart': 'moduleVisibility',
        'lib/app/invoice_actions.dart': 'moduleVisibility',
        'lib/app/form.dart': 'moduleVisibility',
        'lib/app/push.dart': 'moduleVisibility',
        'lib/core/bootstrap_navigation.dart': 'ModuleVisibility',
        'lib/shared/record_inputs.dart': 'moduleVisibility',
        'lib/shared/widgets.dart': 'buildMobileErrorOrUnavailablePanel',
        'lib/extensions/mobile_parity/mobile_parity_extension.dart':
            'moduleVisibility',
        'lib/extensions/mobile_parity/mobile_parity_client.dart':
            'moduleVisibility',
        'lib/extensions/mobile_parity/more_and_search_screens.dart':
            'moduleVisibility',
        'lib/extensions/mobile_parity/payments_screens.dart':
            'moduleVisibility',
        'lib/extensions/mobile_parity/core_settings_menu_screen.dart':
            'isSettingsPageVisible',
        'lib/extensions/ai_assistant/ai_assistant_extension.dart':
            'moduleVisibility',
        'lib/extensions/ai_assistant/ai_assistant_screen.dart':
            'moduleVisibility',
        'lib/extensions/ai_assistant/ai_history_screen.dart':
            'moduleVisibility',
        'lib/extensions/ai_assistant/ai_draft_card.dart': 'moduleVisibility',
      };

      final failures = <String>[];
      for (final entry in gatedFiles.entries) {
        final file = File(entry.key);
        if (!file.existsSync()) {
          failures.add('${entry.key} does not exist');
          continue;
        }
        final content = file.readAsStringSync();
        if (!content.contains(entry.value)) {
          failures.add(
            '${entry.key} is missing required visibility gate "${entry.value}"',
          );
        }
      }

      // Ensure WorkspaceShell always passes dynamic tabs (never falls back to static workspaceTabs)
      final navContent = File('lib/app/navigation.dart').readAsStringSync();
      if (!navContent.contains('tabs: dynamicTabs')) {
        failures.add(
          'WorkspaceShell must pass tabs: dynamicTabs to DockedWorkspaceNav',
        );
      }

      // Ensure ReadPanel never short-circuits hidden modules to "Access restricted"
      final widgetsContent = File('lib/shared/widgets.dart').readAsStringSync();
      if (widgetsContent.contains("'Access restricted'")) {
        failures.add(
          'ReadPanel must delegate error handling to buildMobileErrorOrUnavailablePanel',
        );
      }

      expect(failures, isEmpty, reason: failures.join('\n'));
    });
  });
}
