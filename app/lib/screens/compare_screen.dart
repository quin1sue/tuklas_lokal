import 'dart:async';

import 'package:flutter/material.dart';

import '../api/backend_api_client.dart';
import '../models/app_category.dart';
import '../models/place_details.dart';
import '../models/place_search_response.dart';
import '../services/compare_store.dart';
import '../services/location_store.dart';
import '../theme/app_theme.dart';
import '../utils/geo_distance.dart';
import '../widgets/category_icon.dart';
import '../widgets/category_pill.dart';
import '../widgets/message_state_view.dart';
import '../widgets/place_card.dart';
import '../widgets/place_photo.dart';
import 'place_details_screen.dart';

/// Compare: two or three selected places side by side.
///
/// Selection and Details state live in the shared [CompareStore]. This screen supplies the existing
/// API client, triggers missing Details loads, and displays only fields the app already owns.
/// Selection is not persisted.
class CompareScreen extends StatefulWidget {
  const CompareScreen({
    super.key,
    required this.compareStore,
    required this.onBrowseDiscover,
    this.locationStore,
    this.apiClient,
    this.imageProviderBuilder,
  });

  final CompareStore compareStore;
  final VoidCallback onBrowseDiscover;
  final LocationStore? locationStore;
  final BackendApiClient? apiClient;

  /// Injectable only for offline image tests; production uses Flutter's network image cache.
  final PlaceImageProviderBuilder? imageProviderBuilder;

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  late final BackendApiClient _apiClient;
  late final bool _ownsApiClient;

  bool _detailsOpen = false;
  bool _detailsSyncScheduled = false;

  @override
  void initState() {
    super.initState();
    _apiClient = widget.apiClient ?? BackendApiClient();
    _ownsApiClient = widget.apiClient == null;
    widget.compareStore.addListener(_handleSelectionChanged);
    widget.locationStore?.addListener(_handleLocationChanged);
    _scheduleDetailsSync();
  }

  @override
  void dispose() {
    widget.compareStore.removeListener(_handleSelectionChanged);
    widget.locationStore?.removeListener(_handleLocationChanged);
    if (_ownsApiClient) {
      _apiClient.close();
    }
    super.dispose();
  }

  void _handleSelectionChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
    _scheduleDetailsSync();
  }

  void _handleLocationChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  String _distanceLabel(PlaceSummary place) {
    final LocationStore? store = widget.locationStore;
    if (store == null) {
      return 'Location unavailable';
    }
    if (store.isRequesting) {
      return 'Locating...';
    }
    final location = store.location;
    if (location == null) {
      return 'Location unavailable';
    }
    return formatDistanceAway(
          straightLineDistanceMeters(
            fromLatitude: location.latitude,
            fromLongitude: location.longitude,
            toLatitude: place.latitude,
            toLongitude: place.longitude,
          ),
        ) ??
        'Distance unavailable';
  }

  /// Defers Details loading until after the current frame. This keeps a store notification from
  /// starting another request while other listeners are still being notified, and avoids calling
  /// `setState` during the shell's build.
  void _scheduleDetailsSync() {
    if (_detailsSyncScheduled) {
      return;
    }
    _detailsSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _detailsSyncScheduled = false;
      if (mounted) {
        _syncDetails();
      }
    });
  }

  /// Asks the shared store for any missing Details. The store de-duplicates in-flight requests,
  /// caches successes, and keeps errors until the user explicitly retries.
  void _syncDetails() {
    if (widget.compareStore.count < 2) {
      return;
    }
    for (final PlaceSummary place in widget.compareStore.selected) {
      final String id = place.providerPlaceId;
      if (widget.compareStore.detailFor(id) != null ||
          widget.compareStore.isDetailLoading(id) ||
          widget.compareStore.detailErrorFor(id) != null) {
        continue;
      }
      unawaited(_loadDetails(id));
    }
  }

  Future<void> _loadDetails(String providerPlaceId, {bool retry = false}) {
    return widget.compareStore.loadDetails(
      providerPlaceId,
      (String id) async => (await _apiClient.fetchPlaceDetails(id)).place,
      retry: retry,
    );
  }

  Future<void> _openDetails(PlaceSummary place) async {
    if (_detailsOpen) {
      return;
    }
    _detailsOpen = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlaceDetailsScreen(
            providerPlaceId: place.providerPlaceId,
            apiClient: _apiClient,
          ),
        ),
      );
    } finally {
      _detailsOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final int count = widget.compareStore.count;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          count == 0 ? 'Compare' : 'Compare ($count/${CompareStore.maxPlaces})',
        ),
      ),
      body: SafeArea(top: false, child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    final List<PlaceSummary> places = widget.compareStore.selected;
    if (places.isEmpty) {
      return MessageStateView(
        icon: Icons.compare_arrows,
        title: 'Nothing to compare yet',
        message:
            'Select places from Discover results, Identify candidates, or '
            'Favorites to compare them side by side. You can compare two or '
            'three places at a time.',
        action: FilledButton.icon(
          key: const Key('compare-browse-discover'),
          onPressed: widget.onBrowseDiscover,
          icon: const Icon(Icons.explore_outlined),
          label: const Text('Browse Discover'),
        ),
      );
    }
    if (places.length == 1) {
      return _buildOnePlace(context, places.first);
    }
    return _buildComparison(context, places);
  }

  Widget _buildOnePlace(BuildContext context, PlaceSummary place) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '1 place selected',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              PlaceCard(
                place: place,
                isSelectedForCompare: true,
                distanceLabel: _distanceLabel(place),
                onCompareToggle: () =>
                    widget.compareStore.remove(place.providerPlaceId),
                onTap: () => _openDetails(place),
              ),
              const SizedBox(height: AppSpacing.lg),
              const MessageStateView(
                icon: Icons.add_circle_outline,
                title: 'One more place needed',
                message:
                    'Select at least one more place from Discover, Identify, or '
                    'Favorites to see a comparison.',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildComparison(BuildContext context, List<PlaceSummary> places) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${places.length} places selected',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                TextButton.icon(
                  key: const Key('compare-clear-all'),
                  onPressed: widget.compareStore.clear,
                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                  label: const Text('Clear all'),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Text(
              'Swipe sideways to see every place. Missing fields are shown as '
              'not available.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (int i = 0; i < places.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: AppSpacing.md),
                  SizedBox(
                    width: 232,
                    child: _CompareColumn(
                      place: places[i],
                      distanceLabel: _distanceLabel(places[i]),
                      detail: widget.compareStore.detailFor(
                        places[i].providerPlaceId,
                      ),
                      isLoading: widget.compareStore.isDetailLoading(
                        places[i].providerPlaceId,
                      ),
                      errorMessage: widget.compareStore.detailErrorFor(
                        places[i].providerPlaceId,
                      ),
                      imageProviderBuilder: widget.imageProviderBuilder,
                      onRetry: () =>
                          _loadDetails(places[i].providerPlaceId, retry: true),
                      onRemove: () =>
                          widget.compareStore.remove(places[i].providerPlaceId),
                      onOpenDetails: () => _openDetails(places[i]),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          const Text(
            'Distances are straight-line estimates from your current '
            'location, not walking or driving distance.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppSpacing.lg),
          const Text(
            '© OpenStreetMap contributors  ·  Powered by Geoapify',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _CompareColumn extends StatelessWidget {
  const _CompareColumn({
    required this.place,
    required this.distanceLabel,
    required this.detail,
    required this.isLoading,
    required this.errorMessage,
    required this.imageProviderBuilder,
    required this.onRetry,
    required this.onRemove,
    required this.onOpenDetails,
  });

  final PlaceSummary place;
  final String distanceLabel;
  final PlaceDetail? detail;
  final bool isLoading;
  final String? errorMessage;
  final PlaceImageProviderBuilder? imageProviderBuilder;
  final VoidCallback onRetry;
  final VoidCallback onRemove;
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final AppCategory? category = detail?.category ?? place.category;
    final String? address = detail?.address ?? place.address;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(
                    categoryIcon(category),
                    size: 19,
                    color: AppColors.primary,
                    semanticLabel: category?.label,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(place.name, style: text.titleMedium)),
                IconButton(
                  key: Key('compare-remove-${place.providerPlaceId}'),
                  tooltip: 'Remove from compare',
                  visualDensity: VisualDensity.compact,
                  onPressed: onRemove,
                  icon: const Icon(Icons.close, size: 20),
                  color: AppColors.textSecondary,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (category != null)
              CategoryPill(label: category.label)
            else
              const Text(
                'Not available',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            const SizedBox(height: AppSpacing.sm),
            PlacePhoto(
              key: Key('compare-photo-${place.providerPlaceId}'),
              image: detail?.image,
              imageProviderBuilder: imageProviderBuilder,
              semanticLabel: 'Photo of ${place.name}',
              compact: true,
            ),
            const SizedBox(height: AppSpacing.md),
            if (isLoading) ...<Widget>[
              const LinearProgressIndicator(minHeight: 2),
              const SizedBox(height: AppSpacing.xs),
              const Text(
                'Loading details...',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            if (errorMessage != null) ...<Widget>[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.cloud_off_outlined,
                          size: 15,
                          color: AppColors.danger,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            'Details unavailable',
                            style: text.bodySmall?.copyWith(
                              color: AppColors.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      errorMessage!,
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    TextButton(
                      key: Key('compare-retry-${place.providerPlaceId}'),
                      onPressed: onRetry,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Retry details'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            OutlinedButton.icon(
              key: Key('compare-details-${place.providerPlaceId}'),
              onPressed: onOpenDetails,
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('View details'),
            ),
            const SizedBox(height: AppSpacing.md),
            const Divider(),
            const SizedBox(height: AppSpacing.md),
            _CompareField(label: 'Address', value: address),
            _CompareField(
              label: 'Description',
              value: _detailValue((PlaceDetail value) => value.description),
            ),
            _CompareField(
              label: 'Opening hours',
              value: _detailValue((PlaceDetail value) => value.openingHours),
            ),
            _CompareField(
              label: 'Website',
              value: _detailValue((PlaceDetail value) => value.website),
            ),
            _CompareField(label: 'Distance', value: distanceLabel),
            _CompareField(
              label: 'Coordinates',
              value:
                  '${place.latitude.toStringAsFixed(5)}, '
                  '${place.longitude.toStringAsFixed(5)}',
              isLast: true,
            ),
          ],
        ),
      ),
    );
  }

  /// Details-only fields have three honest states: still loading, failed to load, or a real value
  /// (which may legitimately be absent and therefore "Not available").
  String _detailValue(String? Function(PlaceDetail detail) read) {
    if (isLoading) {
      return 'Loading...';
    }
    if (errorMessage != null) {
      return 'Unavailable';
    }
    final PlaceDetail? loaded = detail;
    if (loaded == null) {
      return 'Not available';
    }
    final String? value = read(loaded);
    if (value == null || value.trim().isEmpty) {
      return 'Not available';
    }
    return value;
  }
}

class _CompareField extends StatelessWidget {
  const _CompareField({
    required this.label,
    required this.value,
    this.isLast = false,
  });

  final String label;
  final String? value;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final String? trimmed = value?.trim();
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label.toUpperCase(),
            style: text.labelSmall?.copyWith(
              color: AppColors.textSecondary,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            trimmed == null || trimmed.isEmpty ? 'Not available' : trimmed,
            style: text.bodySmall,
          ),
        ],
      ),
    );
  }
}
