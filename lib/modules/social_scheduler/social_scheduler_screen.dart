import 'package:flutter/material.dart';
import 'social_scheduler_manifest.dart';

class SocialSchedulerScreen extends StatefulWidget {
  final SocialSchedulerManifest manifest;

  const SocialSchedulerScreen({super.key, required this.manifest});

  @override
  State<SocialSchedulerScreen> createState() => _SocialSchedulerScreenState();
}

class _SocialSchedulerScreenState extends State<SocialSchedulerScreen> {
  int _wizardStep = 0;

  @override
  Widget build(BuildContext context) {
    if (!widget.manifest.visible) {
      return const SizedBox.shrink();
    }

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.manifest.title),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Agenda'),
              Tab(text: 'Approvals'),
              Tab(text: 'Analytics'),
              Tab(text: 'Accounts'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            const Center(child: Text('Scheduled Posts Agenda')),
            Center(
              child: Text(
                widget.manifest.canApprove
                    ? 'Approvals Inbox'
                    : 'Approval permission required',
              ),
            ),
            Center(
              child: Text(
                widget.manifest.canAnalytics
                    ? 'Performance Overview'
                    : 'Analytics permission required',
              ),
            ),
            const Center(
              child: Text('Connect new accounts via the CRM web portal.'),
            ),
          ],
        ),
        floatingActionButton: widget.manifest.canCreate
            ? FloatingActionButton.extended(
                onPressed: () => setState(() => _wizardStep = 0),
                icon: const Icon(Icons.add),
                label: Text('New Post (Step ${_wizardStep + 1}/5)'),
              )
            : null,
      ),
    );
  }
}
