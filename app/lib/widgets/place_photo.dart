import 'package:flutter/material.dart';

import '../models/place_details.dart';
import '../theme/app_theme.dart';

/// Builds an image provider for a backend-supplied HTTPS URL.
///
/// Production uses Flutter's built-in [NetworkImage] and its image cache. Tests inject an in-memory
/// or failing provider so no live image request is made.
typedef PlaceImageProviderBuilder = ImageProvider<Object> Function(String url);

/// One optional provider image, with explicit absent, loading, error, and attribution states.
///
/// This widget never invents a photograph: when [image] is null or its URL was rejected by the
/// backend/model, it renders a neutral placeholder. A failed download is handled locally without
/// affecting the rest of Place Details or Compare.
class PlacePhoto extends StatelessWidget {
  const PlacePhoto({
    super.key,
    required this.image,
    this.imageProviderBuilder,
    this.semanticLabel,
    this.compact = false,
  });

  final PlaceImage? image;
  final PlaceImageProviderBuilder? imageProviderBuilder;
  final String? semanticLabel;
  final bool compact;

  static const Key placeholderKey = Key('place-photo-placeholder');
  static const Key loadingKey = Key('place-photo-loading');
  static const Key errorKey = Key('place-photo-error');
  static const Key imageKey = Key('place-photo-image');
  static const Key attributionKey = Key('place-photo-attribution');
  static const Key licenseKey = Key('place-photo-license');
  static const Key licenseUrlKey = Key('place-photo-license-url');
  static const Key sourceKey = Key('place-photo-source');

  @override
  Widget build(BuildContext context) {
    final PlaceImage? value = image;
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AspectRatio(
          aspectRatio: compact ? 2.2 : 16 / 9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: value == null
                ? _PhotoStatus(
                    key: placeholderKey,
                    icon: Icons.photo_camera_back_outlined,
                    label: 'No place photo available',
                  )
                : Image(
                    key: imageKey,
                    image:
                        imageProviderBuilder?.call(value.url) ??
                        NetworkImage(value.url),
                    fit: BoxFit.cover,
                    semanticLabel: semanticLabel,
                    frameBuilder:
                        (context, child, frame, wasSynchronouslyLoaded) {
                          if (wasSynchronouslyLoaded || frame != null) {
                            return child;
                          }
                          return const _PhotoStatus(
                            key: loadingKey,
                            icon: Icons.downloading_outlined,
                            label: 'Loading photo...',
                            showProgress: true,
                          );
                        },
                    loadingBuilder:
                        (BuildContext context, Widget child, progress) {
                          if (progress == null) {
                            return child;
                          }
                          return const _PhotoStatus(
                            key: loadingKey,
                            icon: Icons.downloading_outlined,
                            label: 'Loading photo...',
                            showProgress: true,
                          );
                        },
                    errorBuilder: (context, error, stackTrace) {
                      return const _PhotoStatus(
                        key: errorKey,
                        icon: Icons.broken_image_outlined,
                        label: 'Photo unavailable',
                      );
                    },
                  ),
          ),
        ),
        if (value != null) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          Text(
            _attributionLabel(value),
            key: attributionKey,
            style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
          if (value.licenseName != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'License: ${value.licenseName}',
              key: licenseKey,
              style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
          if (value.licenseUrl != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            SelectableText(
              'License URL: ${value.licenseUrl}',
              key: licenseUrlKey,
              style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
          if (value.sourceUrl != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            SelectableText(
              'Source: ${value.sourceUrl}',
              key: sourceKey,
              style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ],
      ],
    );
  }

  static String _attributionLabel(PlaceImage image) {
    final String source = switch (image.provider) {
      PlaceImageProvider.wikimediaCommons => 'Wikimedia Commons',
      PlaceImageProvider.geoapify => 'Geoapify place metadata',
      null => '',
    };
    final String? attribution = image.attribution;
    if (source.isEmpty) {
      return attribution == null
          ? 'Image supplied via OpenStreetMap place data'
          : 'Image source: $attribution';
    }
    return attribution == null
        ? 'Image source: $source'
        : 'Image source: $source · $attribution';
  }
}

class _PhotoStatus extends StatelessWidget {
  const _PhotoStatus({
    super.key,
    required this.icon,
    required this.label,
    this.showProgress = false,
  });

  final IconData icon;
  final String label;
  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.surfaceMuted,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (showProgress)
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(icon, size: 28, color: AppColors.textSecondary),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
