import 'dart:async';

import 'package:tuklas_lokal/services/device_location_service.dart';

/// Deterministic, device-free location provider for tests.
class FakeDeviceLocationService implements DeviceLocationService {
  bool serviceEnabled = true;
  DeviceLocationPermission permission = DeviceLocationPermission.granted;
  DeviceLocationPermission? requestResult;
  DeviceLocation? position = const DeviceLocation(
    latitude: 14.12474240750571,
    longitude: 120.99860296217632,
  );
  Object? retrievalError;
  Completer<DeviceLocation>? pendingPosition;
  bool openAppSettingsResult = true;
  bool openLocationSettingsResult = true;

  int serviceChecks = 0;
  int permissionChecks = 0;
  int permissionRequests = 0;
  int positionRequests = 0;
  int appSettingsOpens = 0;
  int locationSettingsOpens = 0;

  @override
  Future<bool> isLocationServiceEnabled() async {
    serviceChecks++;
    return serviceEnabled;
  }

  @override
  Future<DeviceLocationPermission> checkPermission() async {
    permissionChecks++;
    return permission;
  }

  @override
  Future<DeviceLocationPermission> requestPermission() async {
    permissionRequests++;
    return requestResult ?? permission;
  }

  @override
  Future<DeviceLocation> currentLocation() async {
    positionRequests++;
    if (pendingPosition != null) {
      return pendingPosition!.future;
    }
    if (retrievalError != null) {
      throw retrievalError!;
    }
    return position!;
  }

  @override
  Future<bool> openAppSettings() async {
    appSettingsOpens++;
    return openAppSettingsResult;
  }

  @override
  Future<bool> openLocationSettings() async {
    locationSettingsOpens++;
    return openLocationSettingsResult;
  }
}
