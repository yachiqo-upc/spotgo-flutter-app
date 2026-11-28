import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../data/models/guest_session.dart';

class GuestPaymentSelector extends StatelessWidget {
  const GuestPaymentSelector({
    super.key,
    required this.selected,
    this.onSelected,
  });

  final PhysicalPaymentMethod selected;
  final ValueChanged<PhysicalPaymentMethod>? onSelected;

  @override
  Widget build(BuildContext context) {
    const selectedBackground = Color(0xFFE9DFF7);
    const selectedText = Color(0xFF302744);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final method in PhysicalPaymentMethod.values)
          ChoiceChip(
            label: TrText(method.label),
            selected: method == selected,
            onSelected: onSelected == null ? null : (_) => onSelected!(method),
            color: WidgetStateProperty.resolveWith(
              (_) =>
                  method == selected ? selectedBackground : Colors.transparent,
            ),
            checkmarkColor: selectedText,
            labelStyle: TextStyle(
              color: method == selected
                  ? selectedText
                  : AppColors.textSecondary,
            ),
            side: BorderSide(
              color: method == selected
                  ? selectedBackground
                  : AppColors.textSecondary,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
      ],
    );
  }
}
