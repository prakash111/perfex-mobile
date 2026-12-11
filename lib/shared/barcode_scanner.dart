import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_scaffold.dart';
import '../i18n/app_strings.dart';

const _barcodeChannel = MethodChannel('zoomcrm/barcode');

/// Scans a barcode or QR code via native camera channel when available,
/// handling permission denial cleanly and offering a manual barcode input
/// sheet fallback so desktop/CI/devices without scanner plugins never fail.
Future<String?> scanOrEnterBarcode(
  BuildContext context, {
  String? title,
  String? initialValue,
}) async {
  final heading = title ?? tr('Scan or enter barcode');
  try {
    final code = await _barcodeChannel.invokeMethod<String>('scan');
    if (code != null && code.trim().isNotEmpty) {
      return code.trim();
    }
    return null;
  } on PlatformException catch (e) {
    if (!context.mounted) return null;
    final msg = e.code.toLowerCase().contains('permission')
        ? tr(
            'Camera permission is disabled. Enable Camera in system settings or enter the barcode manually below.',
          )
        : (e.message ??
              tr('Camera scanner unavailable. Enter barcode manually below.'));
    return _manualBarcodeSheet(
      context,
      title: heading,
      initialValue: initialValue,
      notice: msg,
    );
  } on MissingPluginException {
    if (!context.mounted) return null;
    return _manualBarcodeSheet(
      context,
      title: heading,
      initialValue: initialValue,
      notice: tr('Enter or scan a SKU / barcode using a keyboard scanner.'),
    );
  }
}

Future<String?> _manualBarcodeSheet(
  BuildContext context, {
  required String title,
  String? initialValue,
  String? notice,
}) => showAppSheet<String>(
  context: context,
  builder: (_) => _ManualBarcodeSheet(
    title: title,
    initialValue: initialValue,
    notice: notice,
  ),
);

class _ManualBarcodeSheet extends StatefulWidget {
  const _ManualBarcodeSheet({
    required this.title,
    this.initialValue,
    this.notice,
  });

  final String title;
  final String? initialValue;
  final String? notice;

  @override
  State<_ManualBarcodeSheet> createState() => _ManualBarcodeSheetState();
}

class _ManualBarcodeSheetState extends State<_ManualBarcodeSheet> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialValue ?? '',
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppSheetFrame(
    title: widget.title,
    icon: Icons.qr_code_scanner_rounded,
    footer: Row(
      spacing: 8,
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Cancel')),
          ),
        ),
        Expanded(
          child: FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
            icon: const Icon(Icons.search),
            label: Text(tr('Lookup')),
          ),
        ),
      ],
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (widget.notice != null)
          Text(
            widget.notice!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        TextField(
          controller: _ctrl,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: tr('Barcode or SKU'),
            hintText: tr('e.g. 8901234567890'),
            prefixIcon: const Icon(Icons.qr_code_2_outlined),
          ),
          onSubmitted: (val) => Navigator.of(context).pop(val.trim()),
        ),
      ],
    ),
  );
}
