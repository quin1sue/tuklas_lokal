import 'dart:async';

import 'package:flutter/material.dart';

import '../api/backend_api_client.dart';
import '../services/compare_store.dart';
import '../services/device_location_service.dart';
import '../services/favorites_repository.dart';
import '../services/favorites_store.dart';
import '../services/location_store.dart';
import '../theme/app_theme.dart';
import 'compare_screen.dart';
import 'discover_screen.dart';
import 'favorites_screen.dart';
import 'identify_screen.dart';

/// Persistent four-destination shell.
///
/// An [IndexedStack] keeps every destination mounted, so Discover retains its query, results, and
/// scroll position when the user visits another tab and comes back. No navigation package is
/// needed for four flat, always-available destinations.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    this.apiClient,
    this.favoritesStore,
    this.compareStore,
    this.locationStore,
  });

  /// Injectable only so widget tests can run offline. Production uses the default client created
  /// by [DiscoverScreen].
  final BackendApiClient? apiClient;

  /// Shared Favorites state for all destinations. When omitted, the shell creates a device-backed
  /// store and owns its lifetime. Tests inject a store with an in-memory repository.
  final FavoritesStore? favoritesStore;

  /// Shared in-memory Compare selection. When omitted, the shell creates one for this app run.
  final CompareStore? compareStore;

  /// Shared opt-in location state. When omitted, the shell creates the device-backed store.
  final LocationStore? locationStore;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;
  late final FavoritesStore _favoritesStore;
  late final bool _ownsFavoritesStore;
  late final CompareStore _compareStore;
  late final bool _ownsCompareStore;
  late final LocationStore _locationStore;
  late final bool _ownsLocationStore;

  @override
  void initState() {
    super.initState();
    _favoritesStore =
        widget.favoritesStore ??
        FavoritesStore(SharedPreferencesFavoritesRepository());
    _ownsFavoritesStore = widget.favoritesStore == null;
    unawaited(_favoritesStore.load());
    _compareStore = widget.compareStore ?? CompareStore();
    _ownsCompareStore = widget.compareStore == null;
    _locationStore =
        widget.locationStore ??
        LocationStore(const GeolocatorDeviceLocationService());
    _ownsLocationStore = widget.locationStore == null;
  }

  @override
  void dispose() {
    if (_ownsFavoritesStore) {
      _favoritesStore.dispose();
    }
    if (_ownsCompareStore) {
      _compareStore.dispose();
    }
    if (_ownsLocationStore) {
      _locationStore.dispose();
    }
    super.dispose();
  }

  void _onDestinationSelected(int index) {
    if (index == _selectedIndex) {
      return;
    }
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: <Widget>[
          DiscoverScreen(
            apiClient: widget.apiClient,
            favoritesStore: _favoritesStore,
            compareStore: _compareStore,
            locationStore: _locationStore,
          ),
          IdentifyScreen(
            apiClient: widget.apiClient,
            favoritesStore: _favoritesStore,
            compareStore: _compareStore,
            locationStore: _locationStore,
          ),
          FavoritesScreen(
            favoritesStore: _favoritesStore,
            compareStore: _compareStore,
            locationStore: _locationStore,
            apiClient: widget.apiClient,
          ),
          CompareScreen(
            compareStore: _compareStore,
            locationStore: _locationStore,
            onBrowseDiscover: () => _onDestinationSelected(0),
            apiClient: widget.apiClient,
          ),
        ],
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: _compareStore,
        builder: (BuildContext context, Widget? _) => DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.outline)),
          ),
          child: NavigationBar(
            selectedIndex: _selectedIndex,
            onDestinationSelected: _onDestinationSelected,
            destinations: <NavigationDestination>[
              const NavigationDestination(
                key: Key('nav-discover'),
                icon: Icon(Icons.explore_outlined),
                selectedIcon: Icon(Icons.explore),
                label: 'Discover',
              ),
              const NavigationDestination(
                key: Key('nav-identify'),
                icon: Icon(Icons.camera_alt_outlined),
                selectedIcon: Icon(Icons.camera_alt),
                label: 'Identify',
              ),
              const NavigationDestination(
                key: Key('nav-favorites'),
                icon: Icon(Icons.favorite_border),
                selectedIcon: Icon(Icons.favorite),
                label: 'Favorites',
              ),
              NavigationDestination(
                key: const Key('nav-compare'),
                icon: _buildCompareNavIcon(Icons.compare_arrows_outlined),
                selectedIcon: _buildCompareNavIcon(Icons.compare_arrows),
                label: 'Compare',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompareNavIcon(IconData icon) {
    final int count = _compareStore.count;
    return Badge(
      isLabelVisible: count > 0,
      label: Text('$count/${CompareStore.maxPlaces}'),
      child: Icon(icon),
    );
  }
}
