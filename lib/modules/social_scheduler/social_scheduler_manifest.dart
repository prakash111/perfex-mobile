class SocialSchedulerManifest {
  final bool visible;
  final String title;
  final bool canCreate;
  final bool canApprove;
  final bool canPublish;
  final bool canAnalytics;
  final bool aiEnabled;
  final String timezone;
  final String locale;
  final String dateFormat;
  final String timeFormat;

  const SocialSchedulerManifest({
    required this.visible,
    this.title = 'Social Scheduler',
    this.canCreate = false,
    this.canApprove = false,
    this.canPublish = false,
    this.canAnalytics = false,
    this.aiEnabled = false,
    this.timezone = 'UTC',
    this.locale = 'en',
    this.dateFormat = 'F j, Y',
    this.timeFormat = 'h:i a',
  });

  factory SocialSchedulerManifest.fromJson(Map<String, dynamic> json) {
    final visible = json['visible'] == true;
    final modules = (json['modules'] as List?) ?? const [];
    if (!visible || modules.isEmpty) {
      return const SocialSchedulerManifest(visible: false);
    }
    final first = Map<String, dynamic>.from(modules.first as Map);
    return SocialSchedulerManifest(
      visible: true,
      title: (first['title'] ?? 'Social Scheduler').toString(),
      canCreate: first['can_create'] == true,
      canApprove: first['can_approve'] == true,
      canPublish: first['can_publish'] == true,
      canAnalytics: first['can_analytics'] == true,
      aiEnabled: first['ai_enabled'] == true,
      timezone: (first['timezone'] ?? 'UTC').toString(),
      locale: (first['locale'] ?? 'en').toString(),
      dateFormat: (first['date_format'] ?? 'F j, Y').toString(),
      timeFormat: (first['time_format'] ?? 'h:i a').toString(),
    );
  }
}
