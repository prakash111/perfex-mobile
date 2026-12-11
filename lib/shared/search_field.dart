import 'dart:async';

import 'package:flutter/material.dart';
import '../i18n/app_strings.dart';

/// Shared debounced search input used across workspace tabs, parity screens,
/// and searchable picker sheets. Owns its [TextEditingController] and
/// [FocusNode] in State so parent rebuilds or inset changes never drop focus.
class SearchField extends StatefulWidget {
  const SearchField({
    required this.hintText,
    required this.onChanged,
    this.initialValue = '',
    this.onSubmitted,
    this.onCleared,
    this.debounce = const Duration(milliseconds: 220),
    this.autofocus = false,
    this.dense = false,
    this.labelText,
    this.textInputAction = TextInputAction.search,
    this.controller,
    this.focusNode,
    this.trailingAction,
    super.key,
  });

  final String hintText;
  final String? labelText;
  final String initialValue;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onCleared;
  final Duration debounce;
  final bool autofocus;
  final bool dense;
  final TextInputAction textInputAction;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final Widget? trailingAction;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  TextEditingController? _ownedController;
  FocusNode? _ownedFocusNode;
  Timer? _debounceTimer;
  late String _lastNotified = widget.initialValue;

  TextEditingController get _controller =>
      widget.controller ??
      (_ownedController ??= TextEditingController(text: widget.initialValue));

  FocusNode get _focusNode =>
      widget.focusNode ?? (_ownedFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _controller;
    _focusNode;
  }

  @override
  void didUpdateWidget(SearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller == null &&
        widget.initialValue != oldWidget.initialValue &&
        widget.initialValue != _controller.text &&
        !_focusNode.hasFocus) {
      _controller.text = widget.initialValue;
      _lastNotified = widget.initialValue;
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _ownedController?.dispose();
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  void _emitChanged(String value) {
    if (value == _lastNotified) return;
    _lastNotified = value;
    widget.onChanged(value);
  }

  void _handleChanged(String value) {
    setState(() {});
    _debounceTimer?.cancel();
    if (widget.debounce <= Duration.zero) {
      _emitChanged(value);
      return;
    }
    _debounceTimer = Timer(widget.debounce, () {
      if (mounted) _emitChanged(value);
    });
  }

  void _handleClear() {
    _debounceTimer?.cancel();
    _controller.clear();
    setState(() {});
    _emitChanged('');
    widget.onCleared?.call();
    widget.onSubmitted?.call('');
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _controller.text.isNotEmpty;
    return TextFormField(
      controller: _controller,
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      textInputAction: widget.textInputAction,
      scrollPadding: const EdgeInsets.only(bottom: 96),
      decoration: InputDecoration(
        labelText: widget.labelText,
        hintText: widget.hintText,
        isDense: widget.dense,
        prefixIcon: const Icon(Icons.search),
        suffixIcon: !hasText && widget.trailingAction == null
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.trailingAction != null) widget.trailingAction!,
                  if (hasText)
                    IconButton(
                      tooltip: tr('Clear search'),
                      icon: const Icon(Icons.close),
                      onPressed: _handleClear,
                    ),
                ],
              ),
      ),
      onChanged: _handleChanged,
      onFieldSubmitted: (value) {
        _debounceTimer?.cancel();
        _emitChanged(value);
        widget.onSubmitted?.call(value);
      },
    );
  }
}
