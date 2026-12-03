import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuklas_lokal/services/device_location_service.dart';
import 'package:tuklas_lokal/services/location_store.dart';

import 'support/location_fakes.dart';

void main() {
  late FakeDeviceLocationService service;
  late LocationStore store;

  setUp(() {
    service = FakeDeviceLocationService();
    store = LocationStore(service);
  });

  tearDown(() {
    store.dispose();
  });

  test('starts unrequested without touching the device provider', () {
    expect(store.status, LocationStatus.notRequested);
    expect(store.hasLocation, isFalse);
    expect(store.location, isNull);
    expect(service.serviceChecks, 0);
    expect(service.permissionChecks, 0);
    expect(service.permissionRequests, 0);
    expect(service.positionRequests, 0);
  });

  test('requests one foreground position when permission is granted', () async {
    await store.requestLocation();
    await Future<void>.delayed(Duration.zero);

    expect(store.status, LocationStatus.available);
    expect(store.hasLocation, isTrue);
    expect(store.location!.latitude, service.position!.latitude);
    expect(service.serviceChecks, 1);
    expect(service.permissionChecks, 1);
    expect(service.permissionRequests, 0);
    expect(service.positionRequests, 1);
  });

  test(
    'requests permission once when it is initially denied and granted',
    () async {
      service.permission = DeviceLocationPermission.denied;
      service.requestResult = DeviceLocationPermission.granted;

      await store.requestLocation();

      expect(store.status, LocationStatus.available);
      expect(service.permissionRequests, 1);
      expect(service.positionRequests, 1);
    },
  );

  test('reports a denied permission without retrieving a position', () async {
    service.permission = DeviceLocationPermission.denied;
    service.requestResult = DeviceLocationPermission.denied;

    await store.requestLocation();

    expect(store.status, LocationStatus.permissionDenied);
    expect(store.hasLocation, isFalse);
    expect(service.permissionRequests, 1);
    expect(service.positionRequests, 0);
  });

  test('reports permanent denial without prompting again', () async {
    service.permission = DeviceLocationPermission.permanentlyDenied;

    await store.requestLocation();

    expect(store.status, LocationStatus.permissionPermanentlyDenied);
    expect(service.permissionRequests, 0);
    expect(service.positionRequests, 0);
  });

  test('reports disabled location services before permission checks', () async {
    service.serviceEnabled = false;

    await store.requestLocation();

    expect(store.status, LocationStatus.servicesDisabled);
    expect(service.permissionChecks, 0);
    expect(service.permissionRequests, 0);
    expect(service.positionRequests, 0);
  });

  test('reports an invalid position as unavailable', () async {
    service.position = const DeviceLocation(latitude: 91, longitude: 120.99);

    await store.requestLocation();

    expect(store.status, LocationStatus.unavailable);
    expect(store.hasLocation, isFalse);
  });

  test('reports a retrieval failure and succeeds on retry', () async {
    service.retrievalError = const DeviceLocationException(
      DeviceLocationFailure.unknown,
    );

    await store.requestLocation();
    expect(store.status, LocationStatus.error);

    service.retrievalError = null;
    await store.requestLocation();

    expect(store.status, LocationStatus.available);
    expect(store.hasLocation, isTrue);
    expect(service.positionRequests, 2);
  });

  test('exposes an in-progress request state', () async {
    final pending = Completer<DeviceLocation>();
    service.pendingPosition = pending;
    final request = store.requestLocation();
    await Future<void>.microtask(() {});

    expect(store.status, LocationStatus.requesting);
    expect(store.isRequesting, isTrue);

    pending.complete(service.position!);
    await request;

    expect(store.status, LocationStatus.available);
    expect(store.isRequesting, isFalse);
  });

  test('ignores a position that completes after disposal', () async {
    final localService = FakeDeviceLocationService();
    final localStore = LocationStore(localService);
    final pending = Completer<DeviceLocation>();
    localService.pendingPosition = pending;
    final request = localStore.requestLocation();
    await Future<void>.microtask(() {});

    localStore.dispose();
    pending.complete(localService.position!);

    await expectLater(request, completes);
  });

  test('notifies listeners only when location state changes', () async {
    var notifications = 0;
    store.addListener(() => notifications++);

    await store.requestLocation();

    expect(notifications, greaterThanOrEqualTo(2));
    expect(store.status, LocationStatus.available);
  });

  test('forwards explicit settings actions', () async {
    expect(await store.openAppSettings(), isTrue);
    expect(await store.openLocationSettings(), isTrue);
    expect(service.appSettingsOpens, 1);
    expect(service.locationSettingsOpens, 1);
  });
}
