import 'package:flutter/material.dart';

import '../services/location_store.dart';
import '../theme/app_theme.dart';

/// Compact, opt-in location control for Discover.
///
/// Distance display is optional, so permission is requested only from this explicit action. The
/// control is independent of search: every status leaves searching available.
class LocationControl extends StatelessWidget {
  const LocationControl({
    super.key,
    required this.locationStore,
    this.compact = false,
  });

  final LocationStore locationStore;

  /// A single-row form for Discover's map mode, where vertical space is tight.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return _buildCompact(context);
    }

    final TextTheme text = Theme.of(context).textTheme;
    final LocationStatus status = locationStore.status;
    final bool requesting = status == LocationStatus.requesting;

    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (requesting)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(
                    status == LocationStatus.available
                        ? Icons.my_location
                        : Icons.location_on_outlined,
                    size: 17,
                    color: status == LocationStatus.available
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    locationStore.statusMessage,
                    style: text.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            if (status != LocationStatus.available &&
                status != LocationStatus.requesting) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: <Widget>[
                  if (status == LocationStatus.notRequested)
                    OutlinedButton.icon(
                      key: const Key('discover-location-enable'),
                      onPressed: locationStore.requestLocation,
                      icon: const Icon(Icons.my_location, size: 17),
                      label: const Text('Use my location'),
                    )
                  else
                    OutlinedButton.icon(
                      key: const Key('discover-location-retry'),
                      onPressed: locationStore.requestLocation,
                      icon: const Icon(Icons.refresh, size: 17),
                      label: const Text('Try again'),
                    ),
                  if (status == LocationStatus.permissionPermanentlyDenied)
                    TextButton(
                      key: const Key('discover-location-open-settings'),
                      onPressed: () => _openAppSettings(context),
                      child: const Text('Open app settings'),
                    ),
                  if (status == LocationStatus.servicesDisabled)
                    TextButton(
                      key: const Key('discover-location-open-services'),
                      onPressed: () => _openLocationSettings(context),
                      child: const Text('Open location settings'),
                    ),
                ],
              ),
            ],
            if (status == LocationStatus.available) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const Key('discover-location-refresh'),
                  onPressed: locationStore.requestLocation,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Update'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCompact(BuildContext context) {
    final LocationStatus status = locationStore.status;
    return Semantics(
      liveRegion: true,
      child: Row(
        children: <Widget>[
          if (status == LocationStatus.requesting)
            const SizedBox(
              width: 15,
              height: 15,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(
              status == LocationStatus.available
                  ? Icons.my_location
                  : Icons.location_on_outlined,
              size: 16,
              color: status == LocationStatus.available
                  ? AppColors.primary
                  : AppColors.textSecondary,
            ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              _compactMessage(status),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textSecondary),
            ),
          ),
          if (status == LocationStatus.notRequested)
            TextButton(
              key: const Key('discover-location-enable'),
              onPressed: locationStore.requestLocation,
              child: const Text('Enable'),
            )
          else if (status == LocationStatus.available)
            TextButton(
              key: const Key('discover-location-refresh'),
              onPressed: locationStore.requestLocation,
              child: const Text('Update'),
            )
          else if (status != LocationStatus.requesting) ...<Widget>[
            if (status == LocationStatus.permissionPermanentlyDenied)
              IconButton(
                key: const Key('discover-location-open-settings'),
                tooltip: 'Open app settings',
                onPressed: () => _openAppSettings(context),
                icon: const Icon(Icons.settings_outlined, size: 19),
              )
            else if (status == LocationStatus.servicesDisabled)
              IconButton(
                key: const Key('discover-location-open-services'),
                tooltip: 'Open location settings',
                onPressed: () => _openLocationSettings(context),
                icon: const Icon(Icons.settings_outlined, size: 19),
              ),
            TextButton(
              key: const Key('discover-location-retry'),
              onPressed: locationStore.requestLocation,
              child: const Text('Retry'),
            ),
          ],
        ],
      ),
    );
  }

  static String _compactMessage(LocationStatus status) {
    switch (status) {
      case LocationStatus.notRequested:
        return 'Show distances from your location';
      case LocationStatus.requesting:
        return 'Finding your location...';
      case LocationStatus.available:
        return 'Using your current location';
      case LocationStatus.permissionDenied:
        return 'Location permission denied';
      case LocationStatus.permissionPermanentlyDenied:
        return 'Location permission denied permanently';
      case LocationStatus.servicesDisabled:
        return 'Location services are off';
      case LocationStatus.unavailable:
        return 'Location unavailable';
      case LocationStatus.error:
        return 'Location could not be retrieved';
    }
  }

  Future<void> _openAppSettings(BuildContext context) async {
    final bool opened = await locationStore.openAppSettings();
    if (!context.mounted || opened) {
      return;
    }
    _showSettingsFailure(context);
  }

  Future<void> _openLocationSettings(BuildContext context) async {
    final bool opened = await locationStore.openLocationSettings();
    if (!context.mounted || opened) {
      return;
    }
    _showSettingsFailure(context);
  }

  void _showSettingsFailure(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Android settings could not be opened.')),
    );
  }
}
