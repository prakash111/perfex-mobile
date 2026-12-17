class SocialSchedulerManifest {
  final bool visible;
  final String title;
  final bool canCreate;
  final bool canApprove;
  final bool canAnalytics;

  const SocialSchedulerManifest({
    required this.visible,
    this.title = 'Social Scheduler',
    this.canCreate = false,
    this.canApprove = false,
    this.canAnalytics = false,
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
      canAnalytics: first['can_analytics'] == true,
    );
  }
}
