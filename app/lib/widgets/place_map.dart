import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../config/map_tile_config.dart';
import '../models/place_search_response.dart';
import '../theme/app_theme.dart';
import '../utils/map_coordinates.dart';

/// Reusable raster map for Search results and one Place Details location.
///
/// Place data is supplied by the app-owned models; this widget only renders the coordinates that
/// the backend returned. It never estimates a location, fetches places, or asks for device
/// location. Tile failures and a missing public map key are shown as explicit states.
class PlaceMap extends StatefulWidget {
  const PlaceMap({
    super.key,
    required this.places,
    required this.config,
    this.selectedPlaceId,
    this.onPlaceSelected,
    this.tileProvider,
    this.fitPadding = const EdgeInsets.fromLTRB(48, 48, 48, 64),
    this.routePoints = const <LatLng>[],
    this.routeOrigin,
    this.routeRevision = 0,
  });

  final List<PlaceSummary> places;
  final MapTileConfig config;
  final String? selectedPlaceId;
  final ValueChanged<PlaceSummary>? onPlaceSelected;

  /// Injectable for offline widget tests. Production uses flutter_map's network provider.
  final TileProvider? tileProvider;

  final EdgeInsets fitPadding;

  /// Real provider route geometry. Empty when no route is active.
  final List<LatLng> routePoints;

  /// The one-shot device origin used for the route, when a valid route is active.
  final LatLng? routeOrigin;

  /// Changes whenever route data is replaced or cleared, so the camera refits.
  final int routeRevision;

  @override
  State<PlaceMap> createState() => _PlaceMapState();
}

class _PlaceMapState extends State<PlaceMap> {
  bool _tileError = false;

  List<PlaceSummary> get _mappablePlaces {
    final Map<String, PlaceSummary> unique = <String, PlaceSummary>{};
    for (final PlaceSummary place in widget.places) {
      if (hasValidMapCoordinates(place.latitude, place.longitude)) {
        unique.putIfAbsent(place.providerPlaceId, () => place);
      }
    }
    return unique.values.toList(growable: false);
  }

  void _onTileError(TileImage tile, Object error, StackTrace? stackTrace) {
    if (!mounted || _tileError) {
      return;
    }
    setState(() {
      _tileError = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final MapTileConfig config = widget.config;
    if (!config.isConfigured) {
      return const _MapStateMessage(
        key: Key('map-key-missing'),
        icon: Icons.key_off_outlined,
        title: 'Map not configured',
        message: MapTileConfig.missingKeyMessage,
      );
    }

    final List<PlaceSummary> places = _mappablePlaces;
    if (places.isEmpty) {
      return const _MapStateMessage(
        key: Key('map-no-coordinates'),
        icon: Icons.location_off_outlined,
        title: 'No mappable places',
        message:
            'No place in these results has usable coordinates, so it cannot '
            'be shown on the map.',
      );
    }

    final List<LatLng> route = widget.routePoints
        .where(
          (point) => hasValidMapCoordinates(point.latitude, point.longitude),
        )
        .toList(growable: false);
    final bool hasRoute = route.length >= 2;
    final LatLng? routeOrigin = widget.routeOrigin;
    final bool hasOrigin =
        routeOrigin != null &&
        hasValidMapCoordinates(routeOrigin.latitude, routeOrigin.longitude);
    final List<LatLng> points = <LatLng>[
      ...places.map((place) => LatLng(place.latitude, place.longitude)),
      if (hasRoute) ...route,
      if (hasOrigin) routeOrigin,
    ];
    final PlaceSummary destination = places.firstWhere(
      (place) => place.providerPlaceId == widget.selectedPlaceId,
      orElse: () => places.first,
    );
    final List<Marker> markers = hasRoute
        ? <Marker>[
            if (hasOrigin)
              Marker(
                key: const ValueKey<String>('route-origin-position'),
                point: routeOrigin,
                width: 44,
                height: 44,
                alignment: Alignment.center,
                child: const _RouteEndpointMarker(
                  key: Key('route-origin-marker'),
                  icon: Icons.trip_origin,
                  label: 'Route start',
                ),
              ),
            Marker(
              key: const ValueKey<String>('route-destination-position'),
              point: LatLng(destination.latitude, destination.longitude),
              width: 48,
              height: 48,
              alignment: Alignment.topCenter,
              child: _RouteEndpointMarker(
                key: const Key('route-destination-marker'),
                icon: Icons.place,
                label: 'Destination: ${destination.name}',
              ),
            ),
            ...places
                .where(
                  (place) =>
                      place.providerPlaceId != destination.providerPlaceId,
                )
                .map(
                  (place) => Marker(
                    key: ValueKey<String>(
                      'map-marker-position-${place.providerPlaceId}',
                    ),
                    point: LatLng(place.latitude, place.longitude),
                    width: 48,
                    height: 48,
                    alignment: Alignment.topCenter,
                    child: _PlaceMarker(
                      place: place,
                      selected: false,
                      onTap: widget.onPlaceSelected == null
                          ? null
                          : () => widget.onPlaceSelected!(place),
                    ),
                  ),
                ),
          ]
        : places
              .map(
                (place) => Marker(
                  key: ValueKey<String>(
                    'map-marker-position-${place.providerPlaceId}',
                  ),
                  point: LatLng(place.latitude, place.longitude),
                  width: 48,
                  height: 48,
                  alignment: Alignment.topCenter,
                  child: _PlaceMarker(
                    place: place,
                    selected: place.providerPlaceId == widget.selectedPlaceId,
                    onTap: widget.onPlaceSelected == null
                        ? null
                        : () => widget.onPlaceSelected!(place),
                  ),
                ),
              )
              .toList(growable: false);

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          FlutterMap(
            key: ValueKey<int>(widget.routeRevision),
            options: MapOptions(
              initialCameraFit: CameraFit.coordinates(
                coordinates: points,
                padding: widget.fitPadding,
                minZoom: 3,
                maxZoom: 16,
              ),
              minZoom: 3,
              maxZoom: 20,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
            ),
            children: <Widget>[
              TileLayer(
                urlTemplate: MapTileConfig.tileUrlTemplate,
                additionalOptions: <String, String>{'apiKey': config.apiKey!},
                userAgentPackageName: 'ph.tuklaslokal.app',
                minZoom: 3,
                maxZoom: 20,
                maxNativeZoom: 20,
                tileProvider: widget.tileProvider,
                errorTileCallback: _onTileError,
              ),
              if (hasRoute)
                PolylineLayer(
                  polylines: <Polyline<Object>>[
                    Polyline<Object>(
                      points: route,
                      strokeWidth: 5,
                      color: AppColors.primary,
                      borderStrokeWidth: 2,
                      borderColor: AppColors.surface,
                    ),
                  ],
                ),
              MarkerLayer(markers: markers),
              const _MapAttribution(),
            ],
          ),
          if (_tileError)
            const Positioned(
              top: AppSpacing.sm,
              left: AppSpacing.sm,
              right: AppSpacing.sm,
              child: _TileErrorBanner(),
            ),
        ],
      ),
    );
  }
}

class _PlaceMarker extends StatelessWidget {
  const _PlaceMarker({
    required this.place,
    required this.selected,
    required this.onTap,
  });

  final PlaceSummary place;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${place.name} map marker',
      child: GestureDetector(
        key: Key('map-marker-${place.providerPlaceId}'),
        onTap: onTap,
        child: Icon(
          Icons.location_on,
          size: selected ? 46 : 38,
          color: selected ? AppColors.primaryDark : AppColors.primary,
          shadows: const <Shadow>[
            Shadow(color: Colors.white, blurRadius: 3),
            Shadow(color: Colors.black26, blurRadius: 5, offset: Offset(0, 1)),
          ],
        ),
      ),
    );
  }
}

class _RouteEndpointMarker extends StatelessWidget {
  const _RouteEndpointMarker({
    super.key,
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.primary, width: 2),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Colors.black26,
              blurRadius: 4,
              offset: Offset(0, 1),
            ),
          ],
        ),
        child: Icon(icon, color: AppColors.primary, size: 24),
      ),
    );
  }
}

class _MapAttribution extends StatelessWidget {
  const _MapAttribution();

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: AppSpacing.xs,
      right: AppSpacing.xs,
      bottom: AppSpacing.xs,
      child: IgnorePointer(
        child: Align(
          alignment: Alignment.bottomRight,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.surface.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: 3,
              ),
              child: Text(
                MapTileConfig.attributionText,
                key: const Key('map-attribution'),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.textPrimary, fontSize: 10.5),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TileErrorBanner extends StatelessWidget {
  const _TileErrorBanner();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: AppColors.outline),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          child: Text(
            'Some map tiles could not load. Check your connection.',
            key: const Key('map-tile-error'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.danger),
          ),
        ),
      ),
    );
  }
}

class _MapStateMessage extends StatelessWidget {
  const _MapStateMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.outline),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 32, color: AppColors.textSecondary),
              const SizedBox(height: AppSpacing.sm),
              Text(title, textAlign: TextAlign.center, style: text.titleMedium),
              const SizedBox(height: AppSpacing.xs),
              Text(
                message,
                textAlign: TextAlign.center,
                style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
