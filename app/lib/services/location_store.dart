import 'package:flutter/foundation.dart';

import '../utils/map_coordinates.dart';
import 'device_location_service.dart';

/// The user-visible state of foreground device location.
enum LocationStatus {
  notRequested,
  requesting,
  available,
  permissionDenied,
  permissionPermanentlyDenied,
  servicesDisabled,
  unavailable,
  error,
}

/// Shared, opt-in foreground location state.
///
/// One instance is created by `HomeShell` and shared with the screens that display distance. The
/// store never requests permission in its constructor and never subscribes to position updates.
/// Each [requestLocation] call performs one permission check/request and one position request.
/// Coordinates are held in memory only and are never logged, persisted, or sent to the backend.
class LocationStore extends ChangeNotifier {
  LocationStore(this._service);

  final DeviceLocationService _service;

  LocationStatus _status = LocationStatus.notRequested;
  DeviceLocation? _location;
  int _requestId = 0;
  bool _disposed = false;

  LocationStatus get status => _status;
  DeviceLocation? get location =>
      _status == LocationStatus.available ? _location : null;
  bool get hasLocation => location != null;
  bool get isRequesting => _status == LocationStatus.requesting;

  String get statusMessage {
    switch (_status) {
      case LocationStatus.notRequested:
        return 'Turn on location to see straight-line distances from where you are.';
      case LocationStatus.requesting:
        return 'Finding your location...';
      case LocationStatus.available:
        return 'Distances use your current location and are straight-line estimates.';
      case LocationStatus.permissionDenied:
        return 'Location permission was denied. Distances stay hidden until you allow it.';
      case LocationStatus.permissionPermanentlyDenied:
        return 'Location permission is permanently denied. Enable it for Tuklas Lokal in Android settings.';
      case LocationStatus.servicesDisabled:
        return 'Location services are turned off. Turn them on in Android settings.';
      case LocationStatus.unavailable:
        return 'Your location is not available right now. Check your GPS signal and try again.';
      case LocationStatus.error:
        return 'Your location could not be retrieved. Please try again.';
    }
  }

  /// Performs an explicit, one-shot foreground location request.
  ///
  /// Permission is requested only after the user taps a location action. A service-disabled or
  /// permanently-denied result stops before any permission prompt. A newer request wins over an
  /// older completion, and results are ignored after disposal.
  Future<void> requestLocation() async {
    if (_disposed || _status == LocationStatus.requesting) {
      return;
    }

    final int requestId = ++_requestId;
    _location = null;
    _status = LocationStatus.requesting;
    _notify();

    try {
      final bool servicesEnabled = await _service.isLocationServiceEnabled();
      if (!_isCurrent(requestId)) {
        return;
      }
      if (!servicesEnabled) {
        _finish(requestId, LocationStatus.servicesDisabled);
        return;
      }

      DeviceLocationPermission permission = await _service.checkPermission();
      if (!_isCurrent(requestId)) {
        return;
      }

      if (permission == DeviceLocationPermission.denied) {
        permission = await _service.requestPermission();
        if (!_isCurrent(requestId)) {
          return;
        }
      }

      switch (permission) {
        case DeviceLocationPermission.denied:
          _finish(requestId, LocationStatus.permissionDenied);
          return;
        case DeviceLocationPermission.permanentlyDenied:
          _finish(requestId, LocationStatus.permissionPermanentlyDenied);
          return;
        case DeviceLocationPermission.granted:
          break;
      }

      final DeviceLocation location = await _service.currentLocation();
      if (!_isCurrent(requestId)) {
        return;
      }
      if (!hasValidCoordinates(location.latitude, location.longitude)) {
        _finish(requestId, LocationStatus.unavailable);
        return;
      }

      _location = location;
      _finish(requestId, LocationStatus.available);
    } on DeviceLocationException catch (error) {
      if (!_isCurrent(requestId)) {
        return;
      }
      _finish(requestId, _statusForFailure(error.failure));
    } catch (error) {
      if (!_isCurrent(requestId)) {
        return;
      }
      debugPrint('Location request failed: ${error.runtimeType}');
      _finish(requestId, LocationStatus.error);
    }
  }

  Future<bool> openAppSettings() => _openSettings(_service.openAppSettings);

  Future<bool> openLocationSettings() =>
      _openSettings(_service.openLocationSettings);

  Future<bool> _openSettings(Future<bool> Function() open) async {
    try {
      return await open();
    } catch (error) {
      debugPrint('Opening location settings failed: ${error.runtimeType}');
      return false;
    }
  }

  void _finish(int requestId, LocationStatus status) {
    if (!_isCurrent(requestId)) {
      return;
    }
    _status = status;
    _notify();
  }

  bool _isCurrent(int requestId) {
    return !_disposed && requestId == _requestId;
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  static LocationStatus _statusForFailure(DeviceLocationFailure failure) {
    switch (failure) {
      case DeviceLocationFailure.servicesDisabled:
        return LocationStatus.servicesDisabled;
      case DeviceLocationFailure.permissionDenied:
        return LocationStatus.permissionDenied;
      case DeviceLocationFailure.permissionPermanentlyDenied:
        return LocationStatus.permissionPermanentlyDenied;
      case DeviceLocationFailure.unavailable:
        return LocationStatus.unavailable;
      case DeviceLocationFailure.timeout:
      case DeviceLocationFailure.unknown:
        return LocationStatus.error;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _requestId++;
    super.dispose();
  }
}
