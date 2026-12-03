import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../api/backend_api_client.dart';
import '../config/map_tile_config.dart';
import '../models/app_category.dart';
import '../models/place_search_response.dart';
import '../services/compare_store.dart';
import '../services/favorites_store.dart';
import '../services/location_store.dart';
import '../theme/app_theme.dart';
import '../utils/geo_distance.dart';
import '../utils/map_coordinates.dart';
import '../widgets/category_filter_bar.dart';
import '../widgets/location_control.dart';
import '../widgets/message_state_view.dart';
import '../widgets/place_card.dart';
import '../widgets/place_map.dart';
import 'place_details_screen.dart';

enum _SearchStatus { initial, loading, success, empty, error }

/// The two presentations of the same Discover results.
enum DiscoverViewMode { list, map }

/// Discover: the name/category search destination.
///
/// The screen owns the current request and explicitly models initial, loading, success, empty, and
/// error states. Category selection never rebuilds provider requests in Flutter: it changes the
/// app-owned filters sent to our Search endpoint. The API client is injectable so widget tests never
/// touch the network. Preserve this search state when the shell keeps the screen alive during tab
/// switches.
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({
    super.key,
    this.apiClient,
    required this.favoritesStore,
    required this.compareStore,
    required this.locationStore,
    this.mapConfig = const MapTileConfig(),
    this.mapTileProvider,
  });

  final BackendApiClient? apiClient;
  final FavoritesStore favoritesStore;
  final CompareStore compareStore;
  final LocationStore locationStore;

  /// Public Geoapify map-tile configuration. Injectable so tests can supply a fake key.
  final MapTileConfig mapConfig;

  /// Injectable only for offline map tests; production uses flutter_map's network provider.
  final TileProvider? mapTileProvider;

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  final TextEditingController _controller = TextEditingController();
  late final BackendApiClient _apiClient;
  late final bool _ownsApiClient;

  _SearchStatus _status = _SearchStatus.initial;
  PlaceSearchResponse? _response;
  String? _errorMessage;
  String? _lastQuery;
  String? _validationError;
  int _requestId = 0;
  AppCategory? _selectedCategory;
  DiscoverViewMode _viewMode = DiscoverViewMode.list;
  String? _selectedMapPlaceId;

  /// Guards against repeated taps opening duplicate Details routes. Reset when the route closes.
  bool _detailsOpen = false;

  @override
  void initState() {
    super.initState();
    _apiClient = widget.apiClient ?? BackendApiClient();
    _ownsApiClient = widget.apiClient == null;
    widget.favoritesStore.addListener(_handleFavoritesChanged);
    widget.compareStore.addListener(_handleCompareChanged);
    widget.locationStore.addListener(_handleLocationChanged);
  }

  @override
  void dispose() {
    widget.favoritesStore.removeListener(_handleFavoritesChanged);
    widget.compareStore.removeListener(_handleCompareChanged);
    widget.locationStore.removeListener(_handleLocationChanged);
    _controller.dispose();
    if (_ownsApiClient) {
      _apiClient.close();
    }
    super.dispose();
  }

  void _handleFavoritesChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _handleCompareChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _handleLocationChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  String? _distanceLabel(PlaceSummary place) {
    final location = widget.locationStore.location;
    if (location == null) {
      return null;
    }
    return formatDistanceAway(
      straightLineDistanceMeters(
        fromLatitude: location.latitude,
        fromLongitude: location.longitude,
        toLatitude: place.latitude,
        toLongitude: place.longitude,
      ),
    );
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

  Future<void> _toggleFavorite(PlaceSummary place) async {
    try {
      await widget.favoritesStore.toggle(place);
    } catch (error) {
      debugPrint('Favorite update failed: ${error.runtimeType}');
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

  Future<void> _submit() async {
    final query = _controller.text.trim();
    if (query.isEmpty && _selectedCategory == null) {
      setState(() {
        _validationError = 'Enter a place name or choose a category.';
      });
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    final requestId = ++_requestId;
    setState(() {
      _validationError = null;
      _lastQuery = query.isEmpty ? null : query;
      _status = _SearchStatus.loading;
      _response = null;
      _errorMessage = null;
    });

    try {
      final response = await _apiClient.searchPlaces(
        name: query.isEmpty ? null : query,
        category: _selectedCategory,
      );
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        _response = response;
        _status = response.places.isEmpty
            ? _SearchStatus.empty
            : _SearchStatus.success;
        _selectedMapPlaceId = _firstMappablePlaceId(response.places);
      });
    } on ApiException catch (error) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        _errorMessage = error.userMessage;
        _status = _SearchStatus.error;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      debugPrint('Unexpected search failure: ${error.runtimeType}');
      setState(() {
        _errorMessage = 'The search could not be completed. Please try again.';
        _status = _SearchStatus.error;
      });
    }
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
            mapConfig: widget.mapConfig,
            mapTileProvider: widget.mapTileProvider,
          ),
        ),
      );
    } finally {
      _detailsOpen = false;
    }
  }

  /// Clears the text query. A selected category remains active and reloads its places; on All,
  /// there is no filter left to search, so the screen returns to its initial prompt.
  void _clear() {
    _controller.clear();
    if (_selectedCategory != null) {
      _submit();
      return;
    }
    _resetToInitial();
  }

  void _selectCategory(AppCategory? category) {
    if (category == _selectedCategory) {
      return;
    }
    _selectedCategory = category;
    if (category == null && _controller.text.trim().isEmpty) {
      _resetToInitial();
      return;
    }
    _submit();
  }

  void _resetToInitial() {
    _requestId++;
    setState(() {
      _status = _SearchStatus.initial;
      _response = null;
      _errorMessage = null;
      _lastQuery = null;
      _validationError = null;
      _selectedMapPlaceId = null;
    });
  }

  bool get _hasQuery => _controller.text.trim().isNotEmpty;

  String get _emptyMessage {
    final String? query = _lastQuery;
    final AppCategory? category = _selectedCategory;
    if (query != null && category != null) {
      return 'No ${category.label} places matched "$query" in '
          'Tagaytay City. Try a different name or category.';
    }
    if (query != null) {
      return 'No results for "$query" in Tagaytay City. Try a different name.';
    }
    if (category != null) {
      return 'No ${category.label} places found in Tagaytay City. '
          'Try another category.';
    }
    return 'No places found in Tagaytay City. Try another category.';
  }

  String get _emptyActionLabel =>
      _hasQuery ? 'Clear search' : 'Show all places';

  VoidCallback get _emptyAction =>
      _hasQuery ? _clear : () => _selectCategory(null);

  static String? _firstMappablePlaceId(List<PlaceSummary> places) {
    for (final PlaceSummary place in places) {
      if (hasValidMapCoordinates(place.latitude, place.longitude)) {
        return place.providerPlaceId;
      }
    }
    return null;
  }

  void _setViewMode(DiscoverViewMode mode) {
    if (mode == _viewMode) {
      return;
    }
    setState(() {
      _viewMode = mode;
      if (mode == DiscoverViewMode.map && _selectedMapPlaceId == null) {
        _selectedMapPlaceId = _firstMappablePlaceId(
          _response?.places ?? const [],
        );
      }
    });
  }

  void _selectMapPlace(PlaceSummary place) {
    setState(() {
      _selectedMapPlaceId = place.providerPlaceId;
    });
  }

  PlaceSummary? get _selectedMapPlace {
    final List<PlaceSummary> places = _response?.places ?? const [];
    for (final PlaceSummary place in places) {
      if (place.providerPlaceId == _selectedMapPlaceId) {
        return place;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: _viewMode == DiscoverViewMode.list
            ? CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: <Widget>[
                  SliverToBoxAdapter(child: _buildHeader(context)),
                  SliverToBoxAdapter(child: _buildSearchControls(context)),
                  ..._buildStateSlivers(context),
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.lg),
                  ),
                ],
              )
            : Column(
                children: <Widget>[
                  _buildCompactHeader(context),
                  _buildSearchControls(context, compact: true),
                  Expanded(child: _buildMapPanel(context)),
                ],
              ),
      ),
    );
  }

  Widget _buildCompactHeader(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: const Icon(
              Icons.landscape_outlined,
              color: Colors.white,
              size: 22,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Tuklas Lokal', style: text.titleMedium),
                Text(
                  'Tagaytay City, Cavite',
                  style: text.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: const Icon(
                  Icons.landscape_outlined,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Tuklas Lokal', style: text.titleLarge),
                    const SizedBox(height: 2),
                    Text(
                      'Tagaytay City, Cavite',
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Find your next stop', style: text.headlineSmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Search by place name or browse a category — from cafes and '
            'hangouts to scenic spots.',
            style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchControls(BuildContext context, {bool compact = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const Key('search-field'),
                  controller: _controller,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _submit(),
                  onChanged: (_) => setState(() {
                    _validationError = null;
                  }),
                  decoration: InputDecoration(
                    hintText: 'Search a place, e.g. Picnic Grove',
                    errorText: _validationError,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _controller.text.isEmpty
                        ? null
                        : IconButton(
                            key: const Key('search-clear'),
                            tooltip: 'Clear search',
                            onPressed: _clear,
                            icon: const Icon(Icons.clear),
                          ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              SizedBox(
                height: 56,
                child: FilledButton(
                  key: const Key('search-submit'),
                  onPressed: _status == _SearchStatus.loading ? null : _submit,
                  child: const Text('Search'),
                ),
              ),
            ],
          ),
          if (!compact) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: <Widget>[
                const Icon(
                  Icons.location_on_outlined,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Results are restricted to Tagaytay City.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Browse by category',
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: AppColors.textPrimary),
            ),
            const SizedBox(height: AppSpacing.xs),
          ] else
            const SizedBox(height: AppSpacing.sm),
          Semantics(
            container: true,
            label: 'Browse by category',
            child: CategoryFilterBar(
              selectedCategory: _selectedCategory,
              onSelected: _selectCategory,
            ),
          ),
          SizedBox(height: compact ? AppSpacing.sm : AppSpacing.md),
          LocationControl(
            locationStore: widget.locationStore,
            compact: compact,
          ),
          SizedBox(height: compact ? AppSpacing.sm : AppSpacing.md),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<DiscoverViewMode>(
              showSelectedIcon: false,
              segments: const <ButtonSegment<DiscoverViewMode>>[
                ButtonSegment<DiscoverViewMode>(
                  value: DiscoverViewMode.list,
                  icon: Icon(Icons.view_list_outlined),
                  label: Text('List', key: Key('discover-view-list')),
                ),
                ButtonSegment<DiscoverViewMode>(
                  value: DiscoverViewMode.map,
                  icon: Icon(Icons.map_outlined),
                  label: Text('Map', key: Key('discover-view-map')),
                ),
              ],
              selected: <DiscoverViewMode>{_viewMode},
              onSelectionChanged: (selection) => _setViewMode(selection.first),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMapPanel(BuildContext context) {
    switch (_status) {
      case _SearchStatus.initial:
        return const MessageStateView(
          icon: Icons.map_outlined,
          title: 'Explore on the map',
          message:
              'Choose a category or search for a Tagaytay place, then see '
              'every result with coordinates on the map.',
        );
      case _SearchStatus.loading:
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              CircularProgressIndicator(),
              SizedBox(height: AppSpacing.md),
              Text('Searching Tagaytay City...'),
            ],
          ),
        );
      case _SearchStatus.error:
        return MessageStateView(
          icon: Icons.cloud_off_outlined,
          title: 'Search unavailable',
          message: _errorMessage ?? 'The search could not be completed.',
          action: OutlinedButton.icon(
            onPressed: _submit,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        );
      case _SearchStatus.empty:
        return MessageStateView(
          icon: Icons.search_off,
          title: 'No places found',
          message: _emptyMessage,
          action: OutlinedButton.icon(
            onPressed: _emptyAction,
            icon: Icon(_hasQuery ? Icons.clear : Icons.apps_outlined),
            label: Text(_emptyActionLabel),
          ),
        );
      case _SearchStatus.success:
        return _buildMapResults(context);
    }
  }

  Widget _buildMapResults(BuildContext context) {
    final PlaceSearchResponse response = _response!;
    final List<PlaceSummary> mappable = response.places
        .where(
          (place) => hasValidMapCoordinates(place.latitude, place.longitude),
        )
        .toList(growable: false);
    final int unplottableCount = response.places.length - mappable.length;
    final PlaceSummary? selected =
        _selectedMapPlace ?? (mappable.isEmpty ? null : mappable.first);

    if (mappable.isEmpty) {
      return MessageStateView(
        icon: Icons.location_off_outlined,
        title: 'No mappable places',
        message:
            '${response.count} ${response.count == 1 ? 'place was' : 'places were'} '
            'found, but none has usable coordinates for the map.',
        action: OutlinedButton.icon(
          onPressed: () => _setViewMode(DiscoverViewMode.list),
          icon: const Icon(Icons.view_list_outlined),
          label: const Text('Show list'),
        ),
      );
    }

    final String cameraKey = mappable
        .map(
          (place) =>
              '${place.providerPlaceId}:${place.latitude}:${place.longitude}',
        )
        .join('|');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${response.count} '
                '${response.count == 1 ? 'place' : 'places'} in '
                '${response.area}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (unplottableCount > 0) ...<Widget>[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '$unplottableCount '
                  '${unplottableCount == 1 ? 'result cannot' : 'results cannot'} '
                  'be shown because coordinates are missing or invalid.',
                  key: const Key('map-invalid-coordinate-note'),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.textSecondary),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: PlaceMap(
              key: ValueKey<String>('discover-map-$cameraKey'),
              places: mappable,
              config: widget.mapConfig,
              selectedPlaceId: selected?.providerPlaceId,
              onPlaceSelected: _selectMapPlace,
              tileProvider: widget.mapTileProvider,
            ),
          ),
        ),
        if (widget.mapConfig.isConfigured && selected != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: _SelectedMapPlaceCard(
              place: selected,
              distanceLabel: _distanceLabel(selected),
              onOpenDetails: () => _openDetails(selected),
            ),
          ),
      ],
    );
  }

  List<Widget> _buildStateSlivers(BuildContext context) {
    switch (_status) {
      case _SearchStatus.initial:
        return const <Widget>[
          SliverToBoxAdapter(
            child: MessageStateView(
              icon: Icons.travel_explore,
              title: 'Explore Tagaytay City',
              message: 'Choose a category to browse places, or search by name.',
            ),
          ),
        ];
      case _SearchStatus.loading:
        return const <Widget>[
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    CircularProgressIndicator(),
                    SizedBox(height: AppSpacing.md),
                    Text('Searching Tagaytay City...'),
                  ],
                ),
              ),
            ),
          ),
        ];
      case _SearchStatus.error:
        return <Widget>[
          SliverToBoxAdapter(
            child: MessageStateView(
              icon: Icons.cloud_off_outlined,
              title: 'Search unavailable',
              message: _errorMessage ?? 'The search could not be completed.',
              action: OutlinedButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ),
          ),
        ];
      case _SearchStatus.empty:
        return <Widget>[
          SliverToBoxAdapter(
            child: MessageStateView(
              icon: Icons.search_off,
              title: 'No places found',
              message: _emptyMessage,
              action: OutlinedButton.icon(
                onPressed: _emptyAction,
                icon: Icon(_hasQuery ? Icons.clear : Icons.apps_outlined),
                label: Text(_emptyActionLabel),
              ),
            ),
          ),
        ];
      case _SearchStatus.success:
        return _resultSlivers(context);
    }
  }

  List<Widget> _resultSlivers(BuildContext context) {
    final response = _response!;
    return <Widget>[
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: Text(
            '${response.count} ${response.count == 1 ? 'place' : 'places'} '
            'in ${response.area}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        sliver: SliverList.separated(
          itemCount: response.places.length,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
          itemBuilder: (context, index) {
            final place = response.places[index];
            return PlaceCard(
              place: place,
              isFavorite: widget.favoritesStore.isFavorite(
                place.providerPlaceId,
              ),
              onFavoriteToggle: () => _toggleFavorite(place),
              isSelectedForCompare: widget.compareStore.isSelected(
                place.providerPlaceId,
              ),
              onCompareToggle: () => _toggleCompare(place),
              distanceLabel: _distanceLabel(place),
              onTap: () => _openDetails(place),
            );
          },
        ),
      ),
      if (response.attribution.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              0,
            ),
            child: Text(
              response.attribution.join('  ·  '),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textSecondary),
              textAlign: TextAlign.center,
            ),
          ),
        ),
    ];
  }
}

class _SelectedMapPlaceCard extends StatelessWidget {
  const _SelectedMapPlaceCard({
    required this.place,
    required this.distanceLabel,
    required this.onOpenDetails,
  });

  final PlaceSummary place;
  final String? distanceLabel;
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final String? category = place.category?.label;
    final String? address = place.address;

    return Card(
      key: const Key('map-selected-place'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.sm,
          AppSpacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.place, size: 20, color: AppColors.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    place.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleSmall,
                  ),
                ),
                TextButton(
                  key: const Key('map-open-details'),
                  onPressed: onOpenDetails,
                  child: const Text('View details'),
                ),
              ],
            ),
            if (category != null)
              Padding(
                padding: const EdgeInsets.only(left: 28),
                child: Text(
                  category,
                  style: text.labelMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            if (address != null && address.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 28, right: AppSpacing.sm),
                child: Text(
                  address,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            if (distanceLabel != null)
              Padding(
                padding: const EdgeInsets.only(
                  left: 28,
                  top: 2,
                  right: AppSpacing.sm,
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.straighten,
                      size: 13,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      distanceLabel!,
                      semanticsLabel: 'Straight-line distance: $distanceLabel',
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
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
