import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A non-interactive category label.
///
/// It is a plain container rather than a `Chip` so it does not suggest filtering, which this slice
/// does not implement.
class CategoryPill extends StatelessWidget {
  const CategoryPill({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: AppColors.accent,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: AppColors.accentText,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
