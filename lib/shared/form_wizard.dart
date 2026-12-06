import 'package:flutter/material.dart';

class FormWizard extends StatelessWidget {
  const FormWizard({
    required this.steps,
    required this.index,
    required this.onBack,
    required this.onNext,
    required this.child,
    required this.actions,
    super.key,
  });

  final List<String> steps;
  final int index;
  final VoidCallback? onBack, onNext;
  final Widget child, actions;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final multi = steps.length > 1;
    return Column(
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
                  'Step ${index + 1} of ${steps.length} · ${steps[index]}',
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
                  semanticsLabel: 'Form progress',
                ),
              ],
            ),
          ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragEnd: !multi
                ? null
                : (details) {
                    final velocity = details.primaryVelocity ?? 0;
                    final forward =
                        Directionality.of(context) == TextDirection.ltr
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
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 230),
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
          ),
        ),
        actions,
      ],
    );
  }
}
