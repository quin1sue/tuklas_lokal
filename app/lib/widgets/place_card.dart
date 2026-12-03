import 'package:flutter/material.dart';

import '../models/app_category.dart';
import '../models/place_search_response.dart';
import '../theme/app_theme.dart';
import 'category_icon.dart';
import 'category_pill.dart';

/// Reusable place summary card used by Discover, Identify, and Favorites.
///
/// The whole card is tappable when [onTap] is provided. [matchReasons] are rendered only when the
/// backend supplies deterministic reasons for an Identify candidate. Favorite and Compare actions
/// are separate tap targets, so either one never opens Details.
class PlaceCard extends StatelessWidget {
  const PlaceCard({
    super.key,
    required this.place,
    this.onTap,
    this.matchReasons = const <String>[],
    this.isFavorite = false,
    this.onFavoriteToggle,
    this.isSelectedForCompare = false,
    this.onCompareToggle,
    this.distanceLabel,
  });

  final PlaceSummary place;
  final VoidCallback? onTap;
  final List<String> matchReasons;
  final bool isFavorite;
  final VoidCallback? onFavoriteToggle;
  final bool isSelectedForCompare;
  final VoidCallback? onCompareToggle;

  /// A preformatted straight-line distance such as `1.2 km away`, when available.
  final String? distanceLabel;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final AppCategory? category = place.category;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('place-card-${place.providerPlaceId}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Icon(
                      categoryIcon(category),
                      color: AppColors.primary,
                      size: 22,
                      semanticLabel: category?.label,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(place.name, style: text.titleMedium),
                        if (category != null) ...<Widget>[
                          const SizedBox(height: AppSpacing.sm),
                          CategoryPill(label: category.label),
                        ],
                        if (place.address != null) ...<Widget>[
                          const SizedBox(height: AppSpacing.sm),
                          _AddressLine(address: place.address!),
                        ],
                        if (distanceLabel != null) ...<Widget>[
                          const SizedBox(height: AppSpacing.xs),
                          _DistanceLine(label: distanceLabel!),
                        ],
                        if (isSelectedForCompare) ...<Widget>[
                          const SizedBox(height: AppSpacing.sm),
                          const _CompareBadge(),
                        ],
                      ],
                    ),
                  ),
                  if (onFavoriteToggle != null || onCompareToggle != null)
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (onFavoriteToggle != null)
                          IconButton(
                            key: Key(
                              'favorite-toggle-${place.providerPlaceId}',
                            ),
                            tooltip: isFavorite
                                ? 'Remove from favorites'
                                : 'Save to favorites',
                            onPressed: onFavoriteToggle,
                            icon: Icon(
                              isFavorite
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                            ),
                            color: isFavorite
                                ? AppColors.primary
                                : AppColors.textSecondary,
                          ),
                        if (onCompareToggle != null)
                          IconButton(
                            key: Key('compare-toggle-${place.providerPlaceId}'),
                            tooltip: isSelectedForCompare
                                ? 'Remove from compare'
                                : 'Add to compare',
                            onPressed: onCompareToggle,
                            icon: const Icon(Icons.compare_arrows),
                            color: isSelectedForCompare
                                ? AppColors.primary
                                : AppColors.textSecondary,
                          ),
                      ],
                    ),
                ],
              ),
              if (matchReasons.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpacing.sm),
                const Divider(),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Why this match',
                  style: text.labelMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                for (final String reason in matchReasons)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Padding(
                          padding: EdgeInsets.only(top: 5),
                          child: Icon(
                            Icons.circle,
                            size: 5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            reason,
                            style: text.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              if (onTap != null) ...<Widget>[
                const SizedBox(height: AppSpacing.sm),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    Text(
                      'View details',
                      style: text.labelMedium?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(
                      Icons.arrow_forward,
                      size: 14,
                      color: AppColors.primary,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CompareBadge extends StatelessWidget {
  const _CompareBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.compare_arrows, size: 13, color: AppColors.primary),
          const SizedBox(width: AppSpacing.xs),
          Text(
            'In compare',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _DistanceLine extends StatelessWidget {
  const _DistanceLine({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        const Icon(Icons.straighten, size: 14, color: AppColors.textSecondary),
        const SizedBox(width: AppSpacing.xs),
        Text(
          label,
          semanticsLabel: 'Straight-line distance: $label',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _AddressLine extends StatelessWidget {
  const _AddressLine({required this.address});

  final String address;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(
            Icons.place_outlined,
            size: 14,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            address,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}
