import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/core_settings_repository.dart';
import '../../core/session.dart';
import '../../shared/app_link_opener.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';
import '../../i18n/app_strings.dart';

/// Mirrors Core Perfex Next's `Admin::resolveSettingsMenu()` hierarchy verbatim
/// and opens every settings page/dialog inside [InAppWebScreen].
class CoreSettingsMenuScreen extends StatefulWidget {
  const CoreSettingsMenuScreen({required this.session, super.key});

  final Session session;

  @override
  State<CoreSettingsMenuScreen> createState() => _CoreSettingsMenuScreenState();
}

class _CoreSettingsMenuScreenState extends State<CoreSettingsMenuScreen> {
  List<Json> _sections = const [];
  String _query = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final cached = MobileParityState.instance.settingsSections;
    if (cached.isNotEmpty) {
      _sections = cached;
      _loading = false;
    }
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_sections.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final res = await MobileParityClient(
        widget.session,
      ).fetchCoreSettingsMenu();
      final list = [
        for (final s in (res['sections'] as List? ?? const []))
          if (s is Map) Map<String, dynamic>.from(s),
      ];
      if (!mounted) return;
      setState(() {
        _sections = list;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_sections.isNotEmpty) {
        setState(() => _loading = false);
      } else {
        setState(() {
          _loading = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _openEntry(Json entry) async {
    final path = entry['path']?.toString().trim() ?? '/admin/settings';
    final label = entry['label']?.toString().trim() ?? tr('Settings');
    await AppLinkOpener.openCrmPath(
      context,
      widget.session,
      path,
      title: label,
    );
    if (mounted) {
      unawaited(CoreSettingsRepository.instance.refresh(widget.session));
      unawaited(
        MobileParityState.instance.loadBillingSettings(
          widget.session,
          refresh: true,
        ),
      );
      unawaited(_load());
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final visibility = widget.session.moduleVisibility;
    final filteredSections = <({String label, List<Json> entries})>[];
    for (final s in _sections) {
      final entries =
          [
            for (final e in (s['entries'] as List? ?? const []))
              if (e is Map) Map<String, dynamic>.from(e),
          ].where((e) {
            final key = (e['key'] ?? e['id'] ?? '').toString();
            if (!visibility.isSettingsPageVisible(key)) return false;
            if (q.isEmpty) return true;
            final title = (e['label'] ?? '').toString().toLowerCase();
            final desc = (e['description'] ?? '').toString().toLowerCase();
            return title.contains(q) ||
                desc.contains(q) ||
                key.toLowerCase().contains(q);
          }).toList();
      if (entries.isNotEmpty) {
        filteredSections.add((
          label: (s['label'] ?? '').toString(),
          entries: entries,
        ));
      }
    }

    return AppScaffold(
      title: tr('Settings'),
      parentRoute: '/more',
      actions: [
        IconButton(
          tooltip: tr('Refresh'),
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: _loading
          ? const SkeletonList()
          : _error != null
          ? StatePanel(
              tr('Unable to load settings'),
              message: _error,
              action: _load,
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  SearchField(
                    hintText: tr('Search CRM settings...'),
                    dense: true,
                    debounce: Duration.zero,
                    onChanged: (v) {
                      if (_query != v) setState(() => _query = v);
                    },
                  ),
                  const SizedBox(height: 14),
                  if (filteredSections.isEmpty)
                    StatePanel(
                      tr('No settings available'),
                      message: tr(
                        'No CRM settings match your filter or role permissions.',
                      ),
                      icon: Icons.tune_outlined,
                    )
                  else
                    for (final section in filteredSections) ...[
                      if (section.label.isNotEmpty) ...[
                        Text(
                          section.label,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                      ],
                      for (final entry in section.entries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Surface(
                            padding: EdgeInsets.zero,
                            child: ListTile(
                              leading: Icon(
                                coreSettingsIcon(entry['icon']?.toString()),
                              ),
                              title: Text(
                                entry['label']?.toString() ?? tr('Settings'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle:
                                  (entry['description'] ?? '')
                                      .toString()
                                      .trim()
                                      .isNotEmpty
                                  ? Text(entry['description'].toString())
                                  : null,
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 6,
                                children: [
                                  if ((entry['badge'] ?? '')
                                      .toString()
                                      .trim()
                                      .isNotEmpty)
                                    Pill(entry['badge'].toString()),
                                  const Icon(Icons.chevron_right),
                                ],
                              ),
                              onTap: () => unawaited(_openEntry(entry)),
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
    );
  }
}

IconData coreSettingsIcon(String? icon) => switch (icon) {
  'cog' || 'cog-6-tooth' => Icons.settings_outlined,
  'swatch' => Icons.palette_outlined,
  'language' => Icons.translate_outlined,
  'code-bracket' || 'code-bracket-square' => Icons.code_outlined,
  'currency-dollar' || 'banknotes' => Icons.payments_outlined,
  'document-text' ||
  'document-duplicate' ||
  'document-check' => Icons.description_outlined,
  'document-currency-dollar' => Icons.receipt_long_outlined,
  'briefcase' => Icons.work_outline,
  'credit-card' => Icons.credit_card_outlined,
  'arrow-path' || 'arrow-path-rounded-square' => Icons.autorenew_outlined,
  'receipt-refund' => Icons.assignment_return_outlined,
  'qr-code' => Icons.qr_code_2_outlined,
  'archive-box' => Icons.inventory_2_outlined,
  'chat-bubble-oval-left' => Icons.confirmation_number_outlined,
  'book-open' => Icons.menu_book_outlined,
  'check-circle' || 'check' => Icons.task_alt_outlined,
  'globe-alt' => Icons.public_outlined,
  'bars-3' => Icons.menu_outlined,
  'adjustments-horizontal' => Icons.tune_outlined,
  'tag' => Icons.sell_outlined,
  'envelope' => Icons.mail_outline,
  'signal' => Icons.wifi_tethering_outlined,
  'bolt' => Icons.bolt_outlined,
  'sparkles' => Icons.auto_awesome_outlined,
  'google' || 'microsoft' => Icons.hub_outlined,
  'device-phone-mobile' => Icons.smartphone_outlined,
  'shield-check' => Icons.verified_user_outlined,
  'server-stack' => Icons.storage_outlined,
  'wrench' => Icons.build_outlined,
  _ => Icons.settings_outlined,
};
