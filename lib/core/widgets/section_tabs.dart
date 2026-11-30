import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../../l10n/app_localizations.dart';

class SectionTabs extends StatelessWidget implements PreferredSizeWidget {
  const SectionTabs(this.labels, {super.key});

  final List<String> labels;

  @override
  Size get preferredSize => const Size.fromHeight(54);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: TabBar(
          tabAlignment: TabAlignment.fill,
          dividerHeight: 0,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorSize: TabBarIndicatorSize.tab,
          indicator: BoxDecoration(
            color: AppColors.primaryMuted,
            borderRadius: BorderRadius.circular(10),
          ),
          tabs: [for (final label in labels) Tab(height: 36, text: context.tr(label))],
        ),
      ),
    ),
  );
}
