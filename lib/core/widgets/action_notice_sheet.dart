import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

Future<bool?> showActionNoticeSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String status,
  required Color statusColor,
  required String action,
  Widget? detail,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: AppColors.surface,
  builder: (sheetContext) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TrText(title, style: Theme.of(sheetContext).textTheme.headlineSmall),
          const SizedBox(height: 12),
          TrText(message, style: Theme.of(sheetContext).textTheme.bodyMedium),
          const SizedBox(height: 12),
          TrText(status, style: TextStyle(color: statusColor)),
          if (detail != null) ...[const SizedBox(height: 14), detail],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.of(sheetContext).pop(true),
            child: TrText(action),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => Navigator.of(sheetContext).pop(false),
            child: const TrText('Close'),
          ),
        ],
      ),
    ),
  ),
);
