import 'package:flutter/material.dart';

import '../api/backend_api_client.dart';
import '../models/place_search_response.dart';
import '../services/compare_store.dart';
import '../services/favorites_store.dart';
import '../services/location_store.dart';
import '../theme/app_theme.dart';
import '../widgets/message_state_view.dart';
import '../widgets/place_card.dart';
import 'place_details_screen.dart';

/// Favorites: locally saved places shared with Discover and Identify.
///
/// The list is owned by [FavoritesStore]; this screen only renders it and forwards add/remove
/// actions. Saved places never require a backend call until the user opens Details.
class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({
    super.key,
    required this.favoritesStore,
    required this.compareStore,
    this.locationStore,
    this.apiClient,
  });

  final FavoritesStore favoritesStore;
  final CompareStore compareStore;
  final LocationStore? locationStore;
  final BackendApiClient? apiClient;

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  late final BackendApiClient _apiClient;
  late final bool _ownsApiClient;
  late final Listenable _sharedListenable;
  bool _detailsOpen = false;

  @override
  void initState() {
    super.initState();
    _apiClient = widget.apiClient ?? BackendApiClient();
    _ownsApiClient = widget.apiClient == null;
    _sharedListenable = Listenable.merge(<Listenable>[
      widget.favoritesStore,
      widget.compareStore,
    ]);
  }

  @override
  void dispose() {
    if (_ownsApiClient) {
      _apiClient.close();
    }
    super.dispose();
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
            locationStore: widget.locationStore,
          ),
        ),
      );
    } finally {
      _detailsOpen = false;
    }
  }

  void _toggleCompare(PlaceSummary place) {
    final CompareStore store = widget.compareStore;
    if (store.isSelected(place.providerPlaceId)) {
      store.remove(place.providerPlaceId);
      return;
    }
    final CompareAddResult result = store.add(place);
    if (result == CompareAddResult.limitReached) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'You can compare up to 3 places. Remove one before adding another.',
          ),
        ),
      );
    }
  }

  Future<void> _remove(PlaceSummary place) async {
    try {
      await widget.favoritesStore.remove(place.providerPlaceId);
    } catch (error) {
      debugPrint('Favorites remove failed: ${error.runtimeType}');
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update favorites. Please try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Favorites')),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: _sharedListenable,
          builder: (BuildContext context, Widget? _) => _buildBody(context),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final FavoritesStore store = widget.favoritesStore;
    if (store.isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            CircularProgressIndicator(),
            SizedBox(height: AppSpacing.md),
            Text('Loading saved places...'),
          ],
        ),
      );
    }
    if (store.status == FavoritesStatus.error) {
      return SingleChildScrollView(
        child: MessageStateView(
          icon: Icons.error_outline,
          title: 'Favorites unavailable',
          message:
              store.errorMessage ??
              'Saved places could not be loaded from this device.',
          action: OutlinedButton.icon(
            key: const Key('favorites-retry'),
            onPressed: store.load,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ),
      );
    }
    if (store.favorites.isEmpty) {
      return const MessageStateView(
        icon: Icons.favorite_border,
        title: 'No saved places yet',
        message:
            'Save a place from Discover results or Identify candidates and it '
            'will appear here, only on this device.',
      );
    }

    final List<PlaceSummary> places = store.favorites;
    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: Text(
              '${places.length} saved '
              '${places.length == 1 ? 'place' : 'places'}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          sliver: SliverList.separated(
            itemCount: places.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
            itemBuilder: (BuildContext context, int index) {
              final PlaceSummary place = places[index];
              return PlaceCard(
                place: place,
                isFavorite: true,
                onFavoriteToggle: () => _remove(place),
                isSelectedForCompare: widget.compareStore.isSelected(
                  place.providerPlaceId,
                ),
                onCompareToggle: () => _toggleCompare(place),
                onTap: () => _openDetails(place),
              );
            },
          ),
        ),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.xl,
            ),
            child: Column(
              children: <Widget>[
                Text(
                  'Favorites are stored on this device only and do not '
                  'synchronize between devices or users.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    height: 1.35,
                  ),
                ),
                SizedBox(height: AppSpacing.sm),
                Text(
                  '© OpenStreetMap contributors  ·  Powered by Geoapify',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
