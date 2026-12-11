import 'package:flutter/material.dart';

import '../core/session.dart' show Json;
import '../i18n/app_strings.dart';

/// Where a record action appears so each action ID renders in exactly one place.
enum RecordActionPlacement {
  appBarChip,
  primaryFooter,
  secondaryFooter,
  overflowMenu,
}

class RecordActionDef {
  const RecordActionDef({
    required this.id,
    required this.label,
    required this.icon,
    required this.placement,
    required this.onTap,
    this.destructive = false,
    this.enabled = true,
    this.disabledReason,
  });

  final String id;
  final String label;
  final IconData icon;
  final RecordActionPlacement placement;
  final bool destructive;
  final bool enabled;
  final String? disabledReason;
  final VoidCallback onTap;
}

class ResolvedRecordActions {
  const ResolvedRecordActions({
    required this.appBarActions,
    required this.primaryFooter,
    required this.secondaryFooter,
    required this.overflowActions,
  });

  final List<RecordActionDef> appBarActions;
  final RecordActionDef? primaryFooter;
  final RecordActionDef? secondaryFooter;
  final List<RecordActionDef> overflowActions;

  List<String> get allIds => [
    for (final a in appBarActions) a.id,
    if (primaryFooter != null) primaryFooter!.id,
    if (secondaryFooter != null) secondaryFooter!.id,
    for (final a in overflowActions) a.id,
  ];
}

/// Normalizes synonym IDs and resolves one deduplicated action set per record.
class RecordActionRegistry {
  RecordActionRegistry._();

  static String canonicalId(String id) =>
      switch (id.trim().toLowerCase().replaceAll('_', '-')) {
        'record-payment' || 'payment' => 'record-payment',
        'send-invoice' || 'send' => 'send',
        'edit-invoice' || 'edit' => 'edit',
        'delete-invoice' || 'delete' => 'delete',
        'copy-invoice' || 'copy' || 'duplicate' => 'copy',
        'convert-to-invoice' || 'convert' => 'convert-to-invoice',
        'mark-as-sent' => 'mark-as-sent',
        'send-overdue-notice' => 'send-overdue-notice',
        'cancel-invoice' || 'cancel' => 'cancel',
        'download-pdf' || 'pdf-download' => 'pdf-download',
        'view-pdf' || 'pdf' || 'pdf-preview' => 'pdf-view',
        'pdf-in' => 'pdf-in',
        'view-public' || 'public-view' => 'public-view',
        'copy-public-link' => 'public-copy',
        'copy-to-credit' => 'copy-to-credit',
        'apply-credit' => 'apply-credit',
        'refresh-rate' => 'refresh-rate',
        'reminders' => 'reminders',
        'ai-assist' || 'ai-assistant' => 'ai-assist',
        'toggle-follow' || 'follow' => 'toggle-follow',
        'mark-won' || 'won' => 'won',
        'mark-lost' || 'lost' => 'lost',
        'mark-completed' || 'complete' => 'complete',
        _ => id.trim().toLowerCase().replaceAll('_', '-'),
      };

  /// Resources whose workflow actions are unified directly into the single
  /// action registry / overflow menu instead of a duplicate "Actions" button.
  static const unifiedWorkflowResources = {
    'invoices',
    'documents',
    'credit_notes',
    'expenses',
    'deals',
    'tickets',
    'tasks',
  };

  static String sheetTitleForResource(String resource) => switch (resource) {
    'invoices' => tr('Invoice actions'),
    'documents' => tr('Document actions'),
    'credit_notes' => tr('Credit note actions'),
    'expenses' => tr('Expense actions'),
    'deals' => tr('Deal actions'),
    'tickets' => tr('Ticket actions'),
    'tasks' => tr('Task actions'),
    'leads' => tr('Lead actions'),
    'contacts' => tr('Contact actions'),
    'companies' => tr('Company actions'),
    _ => tr('Actions'),
  };

  static num _parseAmount(Object? raw) {
    if (raw is num) return raw;
    if (raw is Map) {
      return _parseAmount(raw['amount'] ?? raw['value']);
    }
    return num.tryParse(raw?.toString().replaceAll(',', '') ?? '') ?? 0;
  }

  static String _statusKey(Json row, Json? details) {
    final s = details?['status'] ?? row['status'];
    if (s is Map) {
      return (s['value'] ?? s['name'] ?? s['label'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
    }
    return (s ?? '').toString().trim().toLowerCase();
  }

  /// Resolves deduplicated invoice actions following server + permission rules:
  /// - Matches CRM web `Invoice::canRecordPayment()`: draft, unpaid,
  ///   partially_paid, and overdue allow payments; paid and cancelled disallow
  ///   them (`enabled: false` with the server's disabled reason).
  /// - Places `record-payment` in primary footer and `send` in secondary footer
  ///   (or `edit` as secondary only if `send` is unavailable and `edit` is allowed).
  /// - Puts `ai-assist` in compact AppBar chip.
  /// - Puts all remaining actions once in `overflowActions` (`⋮`).
  static ResolvedRecordActions resolveInvoice({
    required Json row,
    required Json? details,
    required VoidCallback onRecordPayment,
    required VoidCallback onSend,
    required VoidCallback onEdit,
    required VoidCallback onMarkAsSent,
    required VoidCallback onSendOverdueNotice,
    required VoidCallback onCancel,
    required VoidCallback onCopy,
    required VoidCallback onCopyToCredit,
    required VoidCallback onApplyCredit,
    required VoidCallback onViewPdf,
    required VoidCallback onDownloadPdf,
    required VoidCallback onPdfIn,
    required VoidCallback onViewPublic,
    required VoidCallback onCopyPublic,
    required VoidCallback onRefreshRate,
    required VoidCallback onToggleReminders,
    required VoidCallback onDelete,
    List<RecordActionDef> appBarExtras = const [],
  }) {
    final actionsMap = details?['actions'] is Map
        ? Map<String, dynamic>.from(details!['actions'] as Map)
        : const <String, dynamic>{};
    bool allowed(String key) => actionsMap[key] == true;

    final status = _statusKey(row, details);
    final amountDue = details != null && details['amount_due'] != null
        ? _parseAmount(details['amount_due'])
        : _parseAmount(row['amount_due']);
    final canPayByStatus = !{'cancelled', 'paid'}.contains(status);
    final canRecordPayment =
        allowed('record-payment') && canPayByStatus && amountDue > 0;
    final recordPaymentDisabledReason =
        details?['record_payment_reason']?.toString().trim().isNotEmpty == true
        ? details!['record_payment_reason'].toString().trim()
        : (status == 'paid' || amountDue <= 0)
        ? 'Fully paid'
        : 'A payment cannot be recorded for this invoice.';
    final showSend = allowed('send');
    final canEdit = allowed('edit');
    final hasAnyWriteCapability =
        allowed('record-payment') || canEdit || showSend;
    final showDisabledPayment =
        hasAnyWriteCapability && (!canPayByStatus || amountDue <= 0);

    final candidates = <RecordActionDef>[
      ...appBarExtras,
      if (canRecordPayment || showDisabledPayment)
        RecordActionDef(
          id: 'record-payment',
          label: tr('Record payment'),
          icon: Icons.payments_outlined,
          placement: RecordActionPlacement.primaryFooter,
          enabled: canRecordPayment,
          disabledReason: canRecordPayment ? null : recordPaymentDisabledReason,
          onTap: onRecordPayment,
        ),
      if (showSend)
        RecordActionDef(
          id: 'send',
          label: tr('Send invoice'),
          icon: Icons.send_outlined,
          placement: RecordActionPlacement.secondaryFooter,
          onTap: onSend,
        )
      else if (canEdit)
        RecordActionDef(
          id: 'edit',
          label: tr('Edit invoice'),
          icon: Icons.edit_outlined,
          placement: RecordActionPlacement.secondaryFooter,
          onTap: onEdit,
        ),
      if (canEdit && showSend)
        RecordActionDef(
          id: 'edit',
          label: tr('Edit invoice'),
          icon: Icons.edit_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onEdit,
        ),
      if (allowed('mark-as-sent'))
        RecordActionDef(
          id: 'mark-as-sent',
          label: tr('Mark as sent'),
          icon: Icons.mark_email_read_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onMarkAsSent,
        ),
      if (allowed('send-overdue-notice'))
        RecordActionDef(
          id: 'send-overdue-notice',
          label: tr('Send overdue notice'),
          icon: Icons.notification_important_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onSendOverdueNotice,
        ),
      if (allowed('pdf')) ...[
        RecordActionDef(
          id: 'pdf-view',
          label: tr('View PDF'),
          icon: Icons.picture_as_pdf_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onViewPdf,
        ),
        RecordActionDef(
          id: 'pdf-download',
          label: tr('Download PDF'),
          icon: Icons.download_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onDownloadPdf,
        ),
      ],
      if (allowed('pdf-in'))
        RecordActionDef(
          id: 'pdf-in',
          label: tr('Download PDF in…'),
          icon: Icons.translate_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onPdfIn,
        ),
      if (details?['public_url'] is String) ...[
        RecordActionDef(
          id: 'public-view',
          label: tr('Share / public link'),
          icon: Icons.open_in_new_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onViewPublic,
        ),
        RecordActionDef(
          id: 'public-copy',
          label: tr('Copy share link'),
          icon: Icons.link_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onCopyPublic,
        ),
      ],
      if (allowed('copy'))
        RecordActionDef(
          id: 'copy',
          label: tr('Clone invoice'),
          icon: Icons.copy_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onCopy,
        ),
      if (allowed('copy-to-credit'))
        RecordActionDef(
          id: 'copy-to-credit',
          label: tr('Create credit note'),
          icon: Icons.receipt_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onCopyToCredit,
        ),
      if (details?['credit_notes'] is List &&
          (details!['credit_notes'] as List).isNotEmpty)
        RecordActionDef(
          id: 'apply-credit',
          label: tr('Apply credit note'),
          icon: Icons.credit_score_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onApplyCredit,
        ),
      if (allowed('refresh-rate'))
        RecordActionDef(
          id: 'refresh-rate',
          label: tr('Refresh exchange rate'),
          icon: Icons.currency_exchange_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onRefreshRate,
        ),
      if (allowed('reminders'))
        RecordActionDef(
          id: 'reminders',
          label: details?['reminders'] == true
              ? tr('Disable reminders')
              : tr('Enable reminders'),
          icon: details?['reminders'] == true
              ? Icons.notifications_off_outlined
              : Icons.notifications_active_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onToggleReminders,
        ),
      if (allowed('cancel'))
        RecordActionDef(
          id: 'cancel',
          label: tr('Cancel invoice'),
          icon: Icons.cancel_outlined,
          placement: RecordActionPlacement.overflowMenu,
          onTap: onCancel,
        ),
      if (allowed('delete'))
        RecordActionDef(
          id: 'delete',
          label: tr('Delete invoice'),
          icon: Icons.delete_outline_rounded,
          placement: RecordActionPlacement.overflowMenu,
          destructive: true,
          onTap: onDelete,
        ),
    ];

    return deduplicate(candidates);
  }

  /// Resolves deduplicated workflow actions for non-invoice record types
  /// (`documents`, `credit_notes`, `expenses`, `deals`, `tickets`, `tasks`, `leads`, `contacts`, `companies`).
  static List<RecordActionDef> workflowActionsForRecord({
    required String resource,
    required Json row,
    required void Function(String actionKey) onWorkflow,
    VoidCallback? onViewPdf,
    VoidCallback? onStatement,
    VoidCallback? onChangeTaskStatus,
    bool? isFollowingTask,
  }) {
    final status = _statusKey(row, null);
    final items = <RecordActionDef>[];

    switch (resource) {
      case 'documents':
        if (status == 'sent') {
          items.addAll([
            RecordActionDef(
              id: 'accept',
              label: tr('Mark accepted'),
              icon: Icons.check_circle_outline,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('accept'),
            ),
            RecordActionDef(
              id: 'decline',
              label: tr('Mark declined'),
              icon: Icons.cancel_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('decline'),
            ),
          ]);
        }
        if (status != 'converted' && status != 'declined') {
          items.add(
            RecordActionDef(
              id: 'convert-to-invoice',
              label: tr('Convert to invoice'),
              icon: Icons.receipt_long_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('convert_to_invoice'),
            ),
          );
        }
        items.add(
          RecordActionDef(
            id: 'copy',
            label: tr('Duplicate document'),
            icon: Icons.copy_outlined,
            placement: RecordActionPlacement.overflowMenu,
            onTap: () => onWorkflow('copy'),
          ),
        );
        if (onViewPdf != null) {
          items.add(
            RecordActionDef(
              id: 'pdf-view',
              label: tr('Open PDF'),
              icon: Icons.picture_as_pdf_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: onViewPdf,
            ),
          );
        }
      case 'credit_notes':
        final rem = _parseAmount(row['remaining_balance'] ?? row['total']);
        if ((status == 'sent' || status == 'partially_applied') && rem > 0) {
          items.add(
            RecordActionDef(
              id: 'apply-credit',
              label: tr('Apply to invoice'),
              icon: Icons.credit_score_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('apply'),
            ),
          );
        }
        items.add(
          RecordActionDef(
            id: 'copy',
            label: tr('Clone credit note'),
            icon: Icons.copy_outlined,
            placement: RecordActionPlacement.overflowMenu,
            onTap: () => onWorkflow('copy'),
          ),
        );
        if (status != 'void' && _parseAmount(row['amount_applied']) <= 0) {
          items.add(
            RecordActionDef(
              id: 'void',
              label: tr('Void credit note'),
              icon: Icons.block_outlined,
              placement: RecordActionPlacement.overflowMenu,
              destructive: true,
              onTap: () => onWorkflow('void'),
            ),
          );
        }
        if (onViewPdf != null) {
          items.add(
            RecordActionDef(
              id: 'pdf-view',
              label: tr('Open PDF'),
              icon: Icons.picture_as_pdf_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: onViewPdf,
            ),
          );
        }
      case 'expenses':
        if (status == 'draft' || status.isEmpty) {
          items.add(
            RecordActionDef(
              id: 'submit',
              label: tr('Submit expense'),
              icon: Icons.send_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('submit'),
            ),
          );
        }
        if (status == 'submitted') {
          items.addAll([
            RecordActionDef(
              id: 'approve',
              label: tr('Approve expense'),
              icon: Icons.verified_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('approve'),
            ),
            RecordActionDef(
              id: 'reject',
              label: tr('Reject expense'),
              icon: Icons.cancel_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('reject'),
            ),
          ]);
        }
        if (status == 'approved') {
          items.add(
            RecordActionDef(
              id: 'reimburse',
              label: tr('Mark reimbursed'),
              icon: Icons.payments_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('reimburse'),
            ),
          );
        }
        if (row['invoice_id'] == null &&
            (row['billable'] == true || row['billable'] == 1)) {
          items.add(
            RecordActionDef(
              id: 'convert-to-invoice',
              label: tr('Convert to invoice'),
              icon: Icons.receipt_long_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('convert_to_invoice'),
            ),
          );
        }
      case 'deals':
        final isClosed = status == 'won' || status == 'lost';
        if (!isClosed) {
          items.addAll([
            RecordActionDef(
              id: 'won',
              label: tr('Mark won'),
              icon: Icons.emoji_events_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('won'),
            ),
            RecordActionDef(
              id: 'lost',
              label: tr('Mark lost'),
              icon: Icons.cancel_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('lost'),
            ),
          ]);
        } else {
          items.add(
            RecordActionDef(
              id: 'reopen',
              label: tr('Reopen deal'),
              icon: Icons.refresh,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('reopen'),
            ),
          );
        }
      case 'tickets':
        final isSpam = row['is_spam'] == true;
        items.add(
          RecordActionDef(
            id: isSpam ? 'unspam' : 'spam',
            label: isSpam ? tr('Unmark spam') : tr('Mark as spam'),
            icon: Icons.report_gmailerrorred_outlined,
            placement: RecordActionPlacement.overflowMenu,
            onTap: () => onWorkflow(isSpam ? 'unspam' : 'spam'),
          ),
        );
      case 'tasks':
        final done =
            row['completed_at'] != null ||
            (row['status'] is Map && row['status']['is_closed'] == true) ||
            ['done', 'completed', 'complete', 'closed'].contains(status);
        final following = isFollowingTask ?? (row['is_following'] == true);
        items.addAll([
          if (onChangeTaskStatus != null)
            RecordActionDef(
              id: 'change-status',
              label: tr('Change status'),
              icon: Icons.swap_horiz_rounded,
              placement: RecordActionPlacement.overflowMenu,
              onTap: onChangeTaskStatus,
            ),
          if (!done)
            RecordActionDef(
              id: 'complete',
              label: tr('Mark completed'),
              icon: Icons.task_alt,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('complete'),
            )
          else
            RecordActionDef(
              id: 'reopen',
              label: tr('Reopen task'),
              icon: Icons.refresh,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('reopen'),
            ),
          RecordActionDef(
            id: 'copy',
            label: tr('Duplicate task'),
            icon: Icons.copy_outlined,
            placement: RecordActionPlacement.overflowMenu,
            onTap: () => onWorkflow('copy'),
          ),
          RecordActionDef(
            id: 'toggle-follow',
            label: following ? tr('Unfollow') : tr('Follow'),
            icon: following
                ? Icons.notifications_off_outlined
                : Icons.notifications_active_outlined,
            placement: RecordActionPlacement.overflowMenu,
            onTap: () => onWorkflow('toggle_follow'),
          ),
        ]);
      case 'leads':
        final archived = row['is_archived'] == true;
        final converted = row['converted_at'] != null;
        if (!converted) {
          items.add(
            RecordActionDef(
              id: 'convert',
              label: tr('Convert lead'),
              icon: Icons.check_circle_outline,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('convert'),
            ),
          );
        }
        items.add(
          RecordActionDef(
            id: 'lost',
            label: tr('Mark lost'),
            icon: Icons.cancel_outlined,
            placement: RecordActionPlacement.overflowMenu,
            onTap: () => onWorkflow('lost'),
          ),
        );
        items.add(
          RecordActionDef(
            id: archived ? 'unarchive' : 'archive',
            label: archived ? tr('Unarchive lead') : tr('Archive lead'),
            icon: Icons.archive_outlined,
            placement: RecordActionPlacement.overflowMenu,
            onTap: () => onWorkflow(archived ? 'unarchive' : 'archive'),
          ),
        );
      case 'contacts':
      case 'companies':
        if (onStatement != null) {
          items.add(
            RecordActionDef(
              id: 'statement',
              label: tr('Customer statement'),
              icon: Icons.summarize_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: onStatement,
            ),
          );
        }
        if (resource == 'contacts') {
          items.add(
            RecordActionDef(
              id: 'bookmark',
              label: tr('Toggle bookmark'),
              icon: Icons.bookmark_outline,
              placement: RecordActionPlacement.overflowMenu,
              onTap: () => onWorkflow('bookmark'),
            ),
          );
        }
    }

    return deduplicate(items).overflowActions;
  }

  /// Ensures each canonical action ID appears in AT MOST one placement across
  /// app bar chip, primary footer, secondary footer, and overflow menu.
  static ResolvedRecordActions deduplicate(List<RecordActionDef> candidates) {
    final seen = <String>{};
    final appBar = <RecordActionDef>[];
    RecordActionDef? primary;
    RecordActionDef? secondary;
    final overflow = <RecordActionDef>[];

    // Pass 1: priority placements first so overflow never steals or duplicates
    // primary / secondary / app bar items regardless of input list order.
    for (final placement in const [
      RecordActionPlacement.appBarChip,
      RecordActionPlacement.primaryFooter,
      RecordActionPlacement.secondaryFooter,
      RecordActionPlacement.overflowMenu,
    ]) {
      for (final def in candidates) {
        if (def.placement != placement) continue;
        final id = canonicalId(def.id);
        if (!seen.add(id)) continue;
        final normalized = RecordActionDef(
          id: id,
          label: def.label,
          icon: def.icon,
          placement: placement,
          destructive: def.destructive,
          enabled: def.enabled,
          disabledReason: def.disabledReason,
          onTap: def.onTap,
        );
        switch (placement) {
          case RecordActionPlacement.appBarChip:
            appBar.add(normalized);
          case RecordActionPlacement.primaryFooter:
            primary ??= normalized;
          case RecordActionPlacement.secondaryFooter:
            secondary ??= normalized;
          case RecordActionPlacement.overflowMenu:
            overflow.add(normalized);
        }
      }
    }

    return ResolvedRecordActions(
      appBarActions: appBar,
      primaryFooter: primary,
      secondaryFooter: secondary,
      overflowActions: overflow,
    );
  }
}
