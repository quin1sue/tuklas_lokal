import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../api/backend_api_client.dart';
import '../config/map_tile_config.dart';
import '../models/place_details.dart';
import '../models/place_search_response.dart';
import '../services/location_store.dart';
import '../theme/app_theme.dart';
import '../utils/geo_distance.dart';
import '../widgets/category_icon.dart';
import '../widgets/category_pill.dart';
import '../widgets/message_state_view.dart';
import '../widgets/place_map.dart';

enum _DetailsStatus { loading, success, error }

/// Dedicated Place Details screen for one opaque `provider_place_id` from a Search result.
///
/// The screen owns the request and models loading, success, and error states explicitly. A response
/// with missing optional fields is still a success. The API client is injectable for offline tests;
/// when it is supplied by Discover, this screen does not close it.
class PlaceDetailsScreen extends StatefulWidget {
  const PlaceDetailsScreen({
    super.key,
    required this.providerPlaceId,
    this.apiClient,
    this.locationStore,
    this.mapConfig = const MapTileConfig(),
    this.mapTileProvider,
  });

  /// The exact id from the selected Search result. It is passed to the backend unchanged.
  final String providerPlaceId;

  final BackendApiClient? apiClient;

  /// Shared opt-in location state. When omitted, the distance row says location is unavailable.
  final LocationStore? locationStore;

  /// Public Geoapify map-tile configuration. Injectable so tests can supply a fake key.
  final MapTileConfig mapConfig;

  /// Injectable only for offline map tests; production uses flutter_map's network provider.
  final TileProvider? mapTileProvider;

  @override
  State<PlaceDetailsScreen> createState() => _PlaceDetailsScreenState();
}

class _PlaceDetailsScreenState extends State<PlaceDetailsScreen> {
  late final BackendApiClient _apiClient;
  late final bool _ownsApiClient;

  _DetailsStatus _status = _DetailsStatus.loading;
  PlaceDetailResponse? _response;
  String? _errorMessage;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _apiClient = widget.apiClient ?? BackendApiClient();
    _ownsApiClient = widget.apiClient == null;
    widget.locationStore?.addListener(_handleLocationChanged);
    _fetch();
  }

  @override
  void dispose() {
    widget.locationStore?.removeListener(_handleLocationChanged);
    if (_ownsApiClient) {
      _apiClient.close();
    }
    super.dispose();
  }

  void _handleLocationChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _fetch() async {
    final requestId = ++_requestId;
    try {
      final response = await _apiClient.fetchPlaceDetails(
        widget.providerPlaceId,
      );
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        _response = response;
        _status = _DetailsStatus.success;
      });
    } on ApiException catch (error) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        _errorMessage = error.userMessage;
        _status = _DetailsStatus.error;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      debugPrint('Unexpected details failure: ${error.runtimeType}');
      setState(() {
        _errorMessage = 'This place could not be loaded. Please try again.';
        _status = _DetailsStatus.error;
      });
    }
  }

  void _retry() {
    setState(() {
      _status = _DetailsStatus.loading;
      _errorMessage = null;
    });
    _fetch();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Place details')),
      body: SafeArea(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    switch (_status) {
      case _DetailsStatus.loading:
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              CircularProgressIndicator(),
              SizedBox(height: AppSpacing.md),
              Text('Loading place details...'),
            ],
          ),
        );
      case _DetailsStatus.error:
        return SingleChildScrollView(
          child: MessageStateView(
            icon: Icons.cloud_off_outlined,
            title: 'Could not load this place',
            message:
                _errorMessage ?? 'This place could not be loaded. Try again.',
            action: OutlinedButton.icon(
              key: const Key('details-retry'),
              onPressed: _retry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ),
        );
      case _DetailsStatus.success:
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.xl,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: _DetailsBody(
                response: _response!,
                locationStore: widget.locationStore,
                mapConfig: widget.mapConfig,
                mapTileProvider: widget.mapTileProvider,
              ),
            ),
          ),
        );
    }
  }
}

class _DetailsBody extends StatelessWidget {
  const _DetailsBody({
    required this.response,
    required this.locationStore,
    required this.mapConfig,
    this.mapTileProvider,
  });

  final PlaceDetailResponse response;
  final LocationStore? locationStore;
  final MapTileConfig mapConfig;
  final TileProvider? mapTileProvider;

  String _distanceLabel(PlaceDetail place) {
    final LocationStore? store = locationStore;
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

  @override
  Widget build(BuildContext context) {
    final PlaceDetail place = response.place;
    final TextTheme text = Theme.of(context).textTheme;
    final String? description = place.description;
    final String coordinates =
        '${place.latitude.toStringAsFixed(6)}, '
        '${place.longitude.toStringAsFixed(6)}';
    final String distance = _distanceLabel(place);
    final PlaceSummary mapPlace = PlaceSummary(
      providerPlaceId: place.providerPlaceId,
      name: place.name,
      latitude: place.latitude,
      longitude: place.longitude,
      category: place.category,
      address: place.address,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _DetailsHeader(place: place, area: response.area),
        if (description != null && description.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.lg),
          _Section(
            title: 'About',
            child: Text(description, style: text.bodyMedium),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        _Section(
          title: 'Location',
          child: SizedBox(
            height: 220,
            child: PlaceMap(
              key: const Key('details-map'),
              places: <PlaceSummary>[mapPlace],
              config: mapConfig,
              selectedPlaceId: mapPlace.providerPlaceId,
              tileProvider: mapTileProvider,
              fitPadding: const EdgeInsets.all(56),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _Section(
          title: 'Place information',
          child: Column(
            children: <Widget>[
              _InfoRow(
                icon: Icons.place_outlined,
                label: 'Address',
                value: place.address,
              ),
              const Divider(),
              _InfoRow(
                icon: Icons.straighten,
                label: 'Distance',
                value: distance,
              ),
              const Divider(),
              _InfoRow(
                icon: Icons.schedule_outlined,
                label: 'Opening hours',
                value: place.openingHours,
              ),
              const Divider(),
              _InfoRow(
                icon: Icons.language_outlined,
                label: 'Website',
                value: place.website,
              ),
              const Divider(),
              _InfoRow(
                icon: Icons.my_location_outlined,
                label: 'Coordinates',
                value: coordinates,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Distances are straight-line estimates from your current location, '
          'not walking or driving distance. Provider fields are shown only when '
          'supplied.',
          style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
        ),
        if (response.attribution.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          Text(
            response.attribution.join('  ·  '),
            style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}

class _DetailsHeader extends StatelessWidget {
  const _DetailsHeader({required this.place, required this.area});

  final PlaceDetail place;
  final String area;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Icon(
                categoryIcon(place.category),
                color: AppColors.primary,
                size: 28,
                semanticLabel: place.category?.label,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(place.name, style: text.headlineSmall),
                  if (place.category != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.sm),
                    CategoryPill(label: place.category!.label),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.location_on_outlined,
                        size: 14,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          area,
                          style: text.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            child,
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final bool available = value != null && value!.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 18, color: AppColors.textSecondary),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: text.labelMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  available ? value! : 'Not available',
                  style: available
                      ? text.bodyMedium
                      : text.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                          fontStyle: FontStyle.italic,
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
