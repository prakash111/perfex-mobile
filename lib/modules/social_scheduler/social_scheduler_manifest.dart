class SocialSchedulerManifest {
  final bool visible;
  final bool enabled;
  final bool licensed;
  final String title;
  final String category;
  final bool canView;
  final bool canCreate;
  final bool canEdit;
  final bool canDelete;
  final bool canApprove;
  final bool canPublish;
  final bool canManageAccounts;
  final bool canAnalytics;
  final bool requiresApproval;
  final int connectedAccountsCount;
  final bool aiEnabled;
  final String timezone;
  final String locale;
  final String dateFormat;
  final String timeFormat;
  final Map<String, int> platformCharLimits;

  const SocialSchedulerManifest({
    required this.visible,
    this.enabled = false,
    this.licensed = false,
    this.title = 'Social Scheduler',
    this.category = 'Tools & Administration',
    this.canView = false,
    this.canCreate = false,
    this.canEdit = false,
    this.canDelete = false,
    this.canApprove = false,
    this.canPublish = false,
    this.canManageAccounts = false,
    this.canAnalytics = false,
    this.requiresApproval = false,
    this.connectedAccountsCount = 0,
    this.aiEnabled = false,
    this.timezone = 'UTC',
    this.locale = 'en',
    this.dateFormat = 'F j, Y',
    this.timeFormat = 'h:i a',
    this.platformCharLimits = const {},
  });

  factory SocialSchedulerManifest.fromJson(Map<String, dynamic> json) {
    final visible = json['visible'] == true;
    final modules = (json['modules'] as List?) ?? const [];
    if (!visible || modules.isEmpty) {
      return const SocialSchedulerManifest(visible: false);
    }
    final first = Map<String, dynamic>.from(modules.first as Map);
    final perms = first['permissions'] is Map
        ? Map<String, dynamic>.from(first['permissions'] as Map)
        : const <String, dynamic>{};

    final capsRaw = first['capabilities'];
    final charLimits = <String, int>{};
    if (capsRaw is Map) {
      for (final entry in capsRaw.entries) {
        final v = entry.value;
        if (v is Map && v['max_text_length'] != null) {
          final parsed = int.tryParse(v['max_text_length'].toString());
          if (parsed != null && parsed > 0) {
            charLimits[entry.key.toString().toLowerCase()] = parsed;
          }
        }
      }
    }

    final isEnabled = first.containsKey('enabled')
        ? first['enabled'] == true
        : true;
    final isLicensed = first.containsKey('licensed')
        ? first['licensed'] == true
        : true;
    final viewAllowed = perms.containsKey('view')
        ? perms['view'] == true
        : true;

    return SocialSchedulerManifest(
      visible: visible && isEnabled && isLicensed && viewAllowed,
      enabled: isEnabled,
      licensed: isLicensed,
      title: (first['title'] ?? 'Social Scheduler').toString(),
      category: (first['category'] ?? 'Tools & Administration').toString(),
      canView: viewAllowed,
      canCreate: (perms['create'] ?? first['can_create']) == true,
      canEdit: (perms['edit'] ?? first['can_edit']) == true,
      canDelete: (perms['delete'] ?? first['can_delete']) == true,
      canApprove: (perms['approve'] ?? first['can_approve']) == true,
      canPublish: (perms['publish'] ?? first['can_publish']) == true,
      canManageAccounts:
          (perms['manage_accounts'] ?? first['can_manage_accounts']) == true,
      canAnalytics: (perms['analytics'] ?? first['can_analytics']) == true,
      requiresApproval: first['requires_approval'] == true,
      connectedAccountsCount:
          int.tryParse((first['connected_accounts_count'] ?? 0).toString()) ??
          0,
      aiEnabled: first['ai_enabled'] == true,
      timezone: (first['timezone'] ?? 'UTC').toString(),
      locale: (first['locale'] ?? 'en').toString(),
      dateFormat: (first['date_format'] ?? 'F j, Y').toString(),
      timeFormat: (first['time_format'] ?? 'h:i a').toString(),
      platformCharLimits: charLimits,
    );
  }
}
