import 'package:flutter/material.dart';

import '../api/backend_api_client.dart';
import '../models/place_details.dart';
import '../models/route_plan.dart';
import '../services/device_location_service.dart';
import '../services/location_store.dart';
import '../theme/app_theme.dart';
import '../utils/route_format.dart';

enum _RouteStatus { idle, locating, loading, success, error }

/// Explicit route action and state for one Place Details destination.
///
/// The section never requests location or a route on build. Both are started only by a Walking or
/// Driving choice in the profile sheet. The parent receives route changes so the existing Details map
/// can draw the real geometry.
class RouteSection extends StatefulWidget {
  const RouteSection({
    super.key,
    required this.place,
    required this.apiClient,
    required this.locationStore,
    required this.onRouteChanged,
  });

  final PlaceDetail place;
  final BackendApiClient apiClient;
  final LocationStore? locationStore;
  final ValueChanged<RoutePlan?> onRouteChanged;

  @override
  State<RouteSection> createState() => _RouteSectionState();
}

class _RouteSectionState extends State<RouteSection> {
  _RouteStatus _status = _RouteStatus.idle;
  RouteProfile? _profile;
  RoutePlan? _route;
  String? _errorMessage;
  bool _noRoute = false;
  bool _locationFailure = false;
  int _requestId = 0;

  bool get _busy =>
      _status == _RouteStatus.locating || _status == _RouteStatus.loading;

  @override
  void didUpdateWidget(RouteSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.place.providerPlaceId != widget.place.providerPlaceId ||
        oldWidget.place.latitude != widget.place.latitude ||
        oldWidget.place.longitude != widget.place.longitude) {
      _invalidate();
      _status = _RouteStatus.idle;
      _profile = null;
      _route = null;
      _errorMessage = null;
      _noRoute = false;
      _locationFailure = false;
    }
  }

  @override
  void dispose() {
    _requestId++;
    super.dispose();
  }

  void _invalidate() {
    _requestId++;
    widget.onRouteChanged(null);
  }

  Future<void> _chooseProfile() async {
    if (_busy) {
      return;
    }
    final RouteProfile? selected = await showModalBottomSheet<RouteProfile>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext context) {
        final TextTheme text = Theme.of(context).textTheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('Choose a route', style: text.titleLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Uses your current foreground location. The route is calculated '
                  'by the local backend and is not saved.',
                  style: text.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                ListTile(
                  key: const Key('route-profile-walking'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.directions_walk),
                  title: const Text('Walking'),
                  subtitle: const Text('Pedestrian paths and walkable roads'),
                  onTap: () => Navigator.of(context).pop(RouteProfile.walking),
                ),
                ListTile(
                  key: const Key('route-profile-driving'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.directions_car_outlined),
                  title: const Text('Driving'),
                  subtitle: const Text('Road route for a passenger car'),
                  onTap: () => Navigator.of(context).pop(RouteProfile.driving),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || selected == null) {
      return;
    }
    await _startRoute(selected);
  }

  Future<void> _startRoute(RouteProfile profile) async {
    if (_busy) {
      return;
    }
    final LocationStore? store = widget.locationStore;
    if (store == null) {
      _showFailure('Location is unavailable on this screen.');
      return;
    }

    final int requestId = ++_requestId;
    setState(() {
      _profile = profile;
      _status = _RouteStatus.locating;
      _route = null;
      _errorMessage = null;
      _noRoute = false;
      _locationFailure = false;
    });
    widget.onRouteChanged(null);

    if (store.isRequesting) {
      _showFailure(
        'Your location is still being determined. Try again shortly.',
      );
      return;
    }

    DeviceLocation? location = store.location;
    if (location == null) {
      await store.requestLocation();
      if (!mounted || requestId != _requestId) {
        return;
      }
      location = store.location;
      if (location == null) {
        _showFailure(_locationProblem(store));
        return;
      }
    }

    if (!location.latitude.isFinite ||
        !location.longitude.isFinite ||
        location.latitude < -90 ||
        location.latitude > 90 ||
        location.longitude < -180 ||
        location.longitude > 180) {
      _showFailure('Your current location is invalid. Try again.');
      return;
    }

    setState(() {
      _status = _RouteStatus.loading;
    });

    try {
      final RoutePlan route = await widget.apiClient.fetchRoute(
        RouteRequest(
          origin: RoutePoint(
            latitude: location.latitude,
            longitude: location.longitude,
          ),
          destination: RoutePoint(
            latitude: widget.place.latitude,
            longitude: widget.place.longitude,
          ),
          profile: profile,
        ),
      );
      if (!mounted || requestId != _requestId) {
        return;
      }
      if (route.profile != profile) {
        throw const FormatException('Route profile did not match the request.');
      }
      setState(() {
        _route = route;
        _status = _RouteStatus.success;
        _errorMessage = null;
        _noRoute = false;
      });
      widget.onRouteChanged(route);
    } on ApiException catch (error) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      if (error.code == 'no_results') {
        _showNoRoute(profile);
      } else {
        _showFailure(error.userMessage);
      }
    } on FormatException {
      if (!mounted || requestId != _requestId) {
        return;
      }
      _showFailure(
        'The backend returned unusable route data. Please try again.',
      );
    } catch (error) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      debugPrint('Unexpected route failure: ${error.runtimeType}');
      _showFailure('The route could not be loaded. Please try again.');
    }
  }

  void _showFailure(String message) {
    if (!mounted) {
      return;
    }
    setState(() {
      _status = _RouteStatus.error;
      _errorMessage = message;
      _noRoute = false;
      _locationFailure =
          widget.locationStore?.location == null &&
          widget.locationStore?.status != LocationStatus.notRequested;
    });
    widget.onRouteChanged(null);
  }

  void _showNoRoute(RouteProfile profile) {
    if (!mounted) {
      return;
    }
    setState(() {
      _status = _RouteStatus.error;
      _profile = profile;
      _errorMessage =
          'No ${profile.label.toLowerCase()} route was found between your '
          'location and this place.';
      _noRoute = true;
      _locationFailure = false;
    });
    widget.onRouteChanged(null);
  }

  void _cancel() {
    if (!_busy) {
      return;
    }
    _invalidate();
    setState(() {
      _status = _RouteStatus.idle;
      _route = null;
      _errorMessage = null;
      _noRoute = false;
      _locationFailure = false;
    });
  }

  void _clear() {
    _invalidate();
    setState(() {
      _status = _RouteStatus.idle;
      _profile = null;
      _route = null;
      _errorMessage = null;
      _noRoute = false;
      _locationFailure = false;
    });
  }

  String _locationProblem(LocationStore store) {
    switch (store.status) {
      case LocationStatus.permissionDenied:
        return 'Location permission is needed to calculate a route. Allow it and try again.';
      case LocationStatus.permissionPermanentlyDenied:
        return 'Location permission is permanently denied. Enable it for Tuklas Lokal in Android settings.';
      case LocationStatus.servicesDisabled:
        return 'Location services are turned off. Turn them on in Android settings.';
      case LocationStatus.unavailable:
        return 'Your current location is not available. Check your GPS signal and try again.';
      case LocationStatus.error:
        return 'Your current location could not be retrieved. Please try again.';
      case LocationStatus.notRequested:
      case LocationStatus.requesting:
      case LocationStatus.available:
        return 'Your current location is not available. Please try again.';
    }
  }

  Future<void> _openSettings({required bool app}) async {
    final LocationStore? store = widget.locationStore;
    if (store == null) {
      return;
    }
    if (app) {
      await store.openAppSettings();
    } else {
      await store.openLocationSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(
                  Icons.alt_route,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Text('Route', style: text.titleMedium),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            ..._buildContent(context),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildContent(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    switch (_status) {
      case _RouteStatus.idle:
        return <Widget>[
          Text(
            'Get a walking or driving route from your current location to '
            'this place.',
            style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            key: const Key('details-route-action'),
            onPressed: widget.locationStore == null ? null : _chooseProfile,
            icon: const Icon(Icons.directions),
            label: const Text('Get route'),
          ),
          if (widget.locationStore == null) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Location is unavailable on this screen.',
              style: text.bodySmall?.copyWith(color: AppColors.danger),
            ),
          ],
        ];
      case _RouteStatus.locating:
        return <Widget>[
          const LinearProgressIndicator(),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Finding your location...',
            key: const Key('route-locating'),
            style: text.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('route-cancel'),
              onPressed: _cancel,
              child: const Text('Cancel'),
            ),
          ),
        ];
      case _RouteStatus.loading:
        final String profile = _profile?.label ?? 'route';
        return <Widget>[
          const LinearProgressIndicator(),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Loading ${profile.toLowerCase()} route...',
            key: const Key('route-loading'),
            style: text.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('route-cancel'),
              onPressed: _cancel,
              child: const Text('Cancel'),
            ),
          ),
        ];
      case _RouteStatus.success:
        final RoutePlan route = _route!;
        final String distance =
            formatRouteDistance(route.distanceMeters) ?? 'Unavailable';
        final String duration =
            formatRouteDuration(route.durationSeconds) ?? 'Unavailable';
        return <Widget>[
          Text(
            '${route.profile.label} route',
            key: const Key('route-profile-label'),
            style: text.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: <Widget>[
              Expanded(
                child: _RouteMetric(
                  label: 'Route distance',
                  value: distance,
                  valueKey: const Key('route-distance'),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: _RouteMetric(
                  label: 'Estimated time',
                  value: duration,
                  valueKey: const Key('route-duration'),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Route distance and time are provider estimates for this travel '
            'profile, not the straight-line distance.',
            style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
          if (widget.locationStore?.location != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'From your current location to ${widget.place.name}.',
              style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            alignment: WrapAlignment.end,
            children: <Widget>[
              TextButton.icon(
                key: const Key('route-change'),
                onPressed: _chooseProfile,
                icon: const Icon(Icons.swap_horiz, size: 18),
                label: const Text('Change route'),
              ),
              TextButton.icon(
                key: const Key('route-clear'),
                onPressed: _clear,
                icon: const Icon(Icons.close, size: 18),
                label: const Text('Clear route'),
              ),
            ],
          ),
          if (route.attribution.isNotEmpty)
            Text(
              route.attribution.join('  ·  '),
              key: const Key('route-attribution'),
              style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
        ];
      case _RouteStatus.error:
        return <Widget>[
          Text(
            _errorMessage ?? 'The route could not be loaded.',
            key: const Key('route-error'),
            style: text.bodyMedium?.copyWith(color: AppColors.danger),
          ),
          if (_locationFailure) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              children: <Widget>[
                if (widget.locationStore?.status ==
                    LocationStatus.permissionPermanentlyDenied)
                  OutlinedButton(
                    key: const Key('route-open-app-settings'),
                    onPressed: () => _openSettings(app: true),
                    child: const Text('Open app settings'),
                  ),
                if (widget.locationStore?.status ==
                    LocationStatus.servicesDisabled)
                  OutlinedButton(
                    key: const Key('route-open-location-settings'),
                    onPressed: () => _openSettings(app: false),
                    child: const Text('Open location settings'),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            alignment: WrapAlignment.end,
            children: <Widget>[
              TextButton(
                key: const Key('route-clear'),
                onPressed: _clear,
                child: const Text('Clear'),
              ),
              FilledButton.icon(
                key: const Key('route-retry'),
                onPressed: _profile == null
                    ? _chooseProfile
                    : () => _startRoute(_profile!),
                icon: const Icon(Icons.refresh),
                label: Text(_noRoute ? 'Try another route' : 'Retry'),
              ),
            ],
          ),
        ];
    }
  }
}

class _RouteMetric extends StatelessWidget {
  const _RouteMetric({
    required this.label,
    required this.value,
    required this.valueKey,
  });

  final String label;
  final String value;
  final Key valueKey;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: text.labelMedium?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(value, key: valueKey, style: text.titleMedium),
      ],
    );
  }
}
