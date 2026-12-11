import 'package:flutter/material.dart';
import '../i18n/app_strings.dart';

class FormWizard extends StatelessWidget {
  const FormWizard({
    required this.steps,
    required this.index,
    required this.onBack,
    required this.onNext,
    required this.child,
    required this.actions,
    this.embedded = false,
    super.key,
  });

  final List<String> steps;
  final int index;
  final VoidCallback? onBack, onNext;
  final Widget child, actions;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final multi = steps.length > 1;
    final body = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: !multi
          ? null
          : (details) {
              final velocity = details.primaryVelocity ?? 0;
              final forward = Directionality.of(context) == TextDirection.ltr
                  ? velocity < -175
                  : velocity > 175;
              if (forward) {
                onNext?.call();
              } else if (velocity.abs() > 175) {
                onBack?.call();
              }
            },
      child: TweenAnimationBuilder<double>(
        key: ValueKey(index),
        tween: Tween(begin: reduced ? 1 : 0, end: 1),
        duration: reduced ? Duration.zero : const Duration(milliseconds: 230),
        curve: Curves.easeOutCubic,
        builder: (context, value, child) => Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(14 * (1 - value), 0),
            child: child,
          ),
        ),
        child: child,
      ),
    );
    return Column(
      mainAxisSize: embedded ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (multi)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 7,
              children: [
                Text(
                  tr('Step {0} of {1} · {2}', [
                    index + 1,
                    steps.length,
                    tr(steps[index]),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                LinearProgressIndicator(
                  value: (index + 1) / steps.length,
                  minHeight: 5,
                  borderRadius: BorderRadius.circular(4),
                  semanticsLabel: tr('Form progress'),
                ),
              ],
            ),
          ),
        if (embedded) Flexible(child: body) else Expanded(child: body),
        actions,
      ],
    );
  }
}
