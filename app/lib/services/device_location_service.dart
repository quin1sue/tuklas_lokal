import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// App-owned foreground permission state. Background permission is never requested.
enum DeviceLocationPermission { granted, denied, permanentlyDenied }

/// A one-shot WGS84 device position. It is held in memory only and never logged.
class DeviceLocation {
  const DeviceLocation({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

/// Why a one-shot location request could not produce a position.
enum DeviceLocationFailure {
  servicesDisabled,
  permissionDenied,
  permissionPermanentlyDenied,
  timeout,
  unavailable,
  unknown,
}

class DeviceLocationException implements Exception {
  const DeviceLocationException(this.failure);

  final DeviceLocationFailure failure;

  @override
  String toString() => 'DeviceLocationException($failure)';
}

/// Thin boundary around the platform location provider.
///
/// Production uses [GeolocatorDeviceLocationService]. Tests inject a fake so the default suite
/// never asks Android for permission or a real position.
abstract interface class DeviceLocationService {
  Future<bool> isLocationServiceEnabled();

  Future<DeviceLocationPermission> checkPermission();

  Future<DeviceLocationPermission> requestPermission();

  /// Requests one current position; it never starts a position stream.
  Future<DeviceLocation> currentLocation();

  Future<bool> openAppSettings();

  Future<bool> openLocationSettings();
}

class GeolocatorDeviceLocationService implements DeviceLocationService {
  const GeolocatorDeviceLocationService();

  static const LocationSettings _settings = LocationSettings(
    accuracy: LocationAccuracy.high,
    timeLimit: Duration(seconds: 20),
  );

  @override
  Future<bool> isLocationServiceEnabled() {
    return Geolocator.isLocationServiceEnabled();
  }

  @override
  Future<DeviceLocationPermission> checkPermission() async {
    return _mapPermission(await Geolocator.checkPermission());
  }

  @override
  Future<DeviceLocationPermission> requestPermission() async {
    return _mapPermission(await Geolocator.requestPermission());
  }

  @override
  Future<DeviceLocation> currentLocation() async {
    try {
      final Position position = await Geolocator.getCurrentPosition(
        locationSettings: _settings,
      );
      return DeviceLocation(
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } on TimeoutException {
      throw const DeviceLocationException(DeviceLocationFailure.timeout);
    } on LocationServiceDisabledException {
      throw const DeviceLocationException(
        DeviceLocationFailure.servicesDisabled,
      );
    } on PermissionDeniedException {
      throw const DeviceLocationException(
        DeviceLocationFailure.permissionDenied,
      );
    } catch (_) {
      throw const DeviceLocationException(DeviceLocationFailure.unknown);
    }
  }

  @override
  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();

  static DeviceLocationPermission _mapPermission(
    LocationPermission permission,
  ) {
    switch (permission) {
      case LocationPermission.whileInUse:
      case LocationPermission.always:
        return DeviceLocationPermission.granted;
      case LocationPermission.deniedForever:
        return DeviceLocationPermission.permanentlyDenied;
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        return DeviceLocationPermission.denied;
    }
  }
}
