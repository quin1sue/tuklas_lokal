import 'package:flutter/material.dart';

import '../models/app_category.dart';
import '../theme/app_theme.dart';
import 'category_icon.dart';

/// Horizontally scrollable category filters for Discover.
///
/// `null` means All: the search is not restricted by an app category. Categories come from the
/// app-owned [AppCategory] enum, which mirrors the backend contract, so no category request is
/// needed.
class CategoryFilterBar extends StatelessWidget {
  const CategoryFilterBar({
    super.key,
    required this.selectedCategory,
    required this.onSelected,
    this.enabled = true,
  });

  final AppCategory? selectedCategory;
  final ValueChanged<AppCategory?> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const Key('category-filter-scroll'),
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          _CategoryChip(
            chipKey: const Key('category-all'),
            label: 'All',
            icon: Icons.apps_outlined,
            selected: selectedCategory == null,
            enabled: enabled,
            onSelected: () => onSelected(null),
          ),
          for (final AppCategory category in AppCategory.values) ...<Widget>[
            const SizedBox(width: AppSpacing.sm),
            _CategoryChip(
              chipKey: Key('category-${category.value}'),
              label: category.label,
              icon: categoryIcon(category),
              selected: selectedCategory == category,
              enabled: enabled,
              onSelected: () => onSelected(category),
            ),
          ],
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.chipKey,
    required this.label,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  final Key chipKey;
  final String label;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final Color foreground = selected
        ? AppColors.primaryDark
        : AppColors.textSecondary;

    return ChoiceChip(
      key: chipKey,
      label: Text(label),
      avatar: Icon(icon, size: 16, color: foreground),
      selected: selected,
      showCheckmark: false,
      onSelected: enabled ? (_) => onSelected() : null,
      selectedColor: AppColors.primarySoft,
      backgroundColor: AppColors.surface,
      disabledColor: AppColors.surfaceMuted,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      side: BorderSide(color: selected ? AppColors.primary : AppColors.outline),
      labelStyle: TextStyle(
        color: foreground,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    );
  }
}
