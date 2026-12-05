import 'package:flutter/material.dart';
import '../core/session.dart';
import '../data/repository.dart';
import 'form.dart';

class QuickCreateSheet extends StatelessWidget {
  const QuickCreateSheet(this.repo, this.fields, this.label, {super.key});
  final GenericResourceRepository repo;
  final List<Json> fields;
  final String label;

  static Future<Object?> show(
    BuildContext context,
    GenericResourceRepository repo,
    List<Json> fields,
    String label,
  ) async {
    final focused = FocusManager.instance.primaryFocus;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final result = await showModalBottomSheet<Object?>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      barrierColor: Theme.of(context).colorScheme.scrim.withValues(alpha: .62),
      sheetAnimationStyle: reduced
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: Duration(milliseconds: 550),
              reverseDuration: Duration(milliseconds: 350),
            ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (context) => QuickCreateSheet(repo, fields, label),
    );
    if (focused?.context?.mounted == true) focused?.requestFocus();
    return result;
  }

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: .88,
    child: RecordForm(repo, fields, null, resourceLabel: label, embedded: true),
  );
}
