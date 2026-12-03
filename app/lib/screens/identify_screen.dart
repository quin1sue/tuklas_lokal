import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';

import '../api/backend_api_client.dart';
import '../config/identify_limits.dart';
import '../models/identify_response.dart';
import '../models/place_search_response.dart';
import '../services/compare_store.dart';
import '../services/favorites_store.dart';
import '../services/location_store.dart';
import '../services/place_image_picker.dart';
import '../theme/app_theme.dart';
import '../widgets/message_state_view.dart';
import '../widgets/place_card.dart';
import 'place_details_screen.dart';

enum _IdentifyStatus {
  initial,
  picking,
  preview,
  uploading,
  matched,
  possibleMatches,
  insufficientEvidence,
  noMatches,
  unknownOutcome,
  error,
}

/// Identify: photo selection, preview, upload, and honest result states.
///
/// The screen owns one explicit status instead of independent booleans. Image selection and the API
/// client are injectable so widget tests run without a camera or network.
class IdentifyScreen extends StatefulWidget {
  const IdentifyScreen({
    super.key,
    this.apiClient,
    this.imagePicker,
    required this.favoritesStore,
    required this.compareStore,
    this.locationStore,
  });

  final BackendApiClient? apiClient;
  final PlaceImagePicker? imagePicker;
  final FavoritesStore favoritesStore;
  final CompareStore compareStore;
  final LocationStore? locationStore;

  @override
  State<IdentifyScreen> createState() => _IdentifyScreenState();
}

class _IdentifyScreenState extends State<IdentifyScreen> {
  late final BackendApiClient _apiClient;
  late final bool _ownsApiClient;
  late final PlaceImagePicker _imagePicker;

  _IdentifyStatus _status = _IdentifyStatus.initial;
  PickedPlaceImage? _image;
  IdentifyResponse? _response;
  String? _errorTitle;
  String? _errorMessage;
  bool _errorCanRetryUpload = false;
  ImageSource? _lastPickSource;
  int _requestId = 0;
  bool _detailsOpen = false;

  @override
  void initState() {
    super.initState();
    _apiClient = widget.apiClient ?? BackendApiClient();
    _ownsApiClient = widget.apiClient == null;
    _imagePicker = widget.imagePicker ?? DevicePlaceImagePicker();
    widget.favoritesStore.addListener(_handleFavoritesChanged);
    widget.compareStore.addListener(_handleCompareChanged);
  }

  @override
  void dispose() {
    widget.favoritesStore.removeListener(_handleFavoritesChanged);
    widget.compareStore.removeListener(_handleCompareChanged);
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

  Future<void> _pick(ImageSource source) async {
    if (_status == _IdentifyStatus.picking ||
        _status == _IdentifyStatus.uploading) {
      return;
    }

    final _IdentifyStatus previous = _status;
    final int requestId = ++_requestId;
    setState(() {
      _status = _IdentifyStatus.picking;
      _lastPickSource = source;
      _errorTitle = null;
      _errorMessage = null;
    });

    try {
      final PickedPlaceImage? picked = await _imagePicker.pick(source);
      if (!mounted || requestId != _requestId) {
        return;
      }
      if (picked == null) {
        // Cancelling the system picker is not an error.
        setState(() {
          _status = previous == _IdentifyStatus.picking
              ? _IdentifyStatus.initial
              : previous;
        });
        return;
      }
      if (!picked.hasSupportedType) {
        _showImageProblem(
          'Unsupported image',
          'Choose a JPEG, PNG, or WebP image.',
        );
        return;
      }
      if (picked.sizeBytes <= 0) {
        _showImageProblem(
          'Image unavailable',
          'This image could not be read. Choose another photo.',
        );
        return;
      }
      if (picked.sizeBytes > IdentifyLimits.maxImageBytes) {
        _showImageProblem(
          'Image too large',
          'Choose an image smaller than 8 MB '
              '(${IdentifyLimits.supportedFormatsLabel}).',
        );
        return;
      }

      setState(() {
        _image = picked;
        _response = null;
        _status = _IdentifyStatus.preview;
      });
    } on PlatformException {
      if (!mounted || requestId != _requestId) {
        return;
      }
      _showImageProblem(
        'Photo access unavailable',
        'Camera or photo access was denied. Allow access in Android '
            'settings, then try again.',
      );
    } catch (error) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      debugPrint('Image selection failed: ${error.runtimeType}');
      _showImageProblem(
        'Could not open photos',
        'The camera or gallery could not be opened. Please try again.',
      );
    }
  }

  void _showImageProblem(String title, String message) {
    setState(() {
      _status = _IdentifyStatus.error;
      _errorTitle = title;
      _errorMessage = message;
      _errorCanRetryUpload = false;
    });
  }

  Future<void> _submit() async {
    final PickedPlaceImage? image = _image;
    if (image == null || _status == _IdentifyStatus.uploading) {
      return;
    }

    final int requestId = ++_requestId;
    setState(() {
      _status = _IdentifyStatus.uploading;
      _errorTitle = null;
      _errorMessage = null;
    });

    try {
      final IdentifyResponse response = await _apiClient.identifyPlace(
        imagePath: image.path,
        contentType: image.contentType,
      );
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        _response = response;
        _status = _statusForOutcome(response.outcome);
      });
    } on ApiException catch (error) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      setState(() {
        _status = _IdentifyStatus.error;
        _errorTitle = _titleForCode(error.code);
        _errorMessage = error.userMessage;
        _errorCanRetryUpload =
            error.code != 'invalid_image' && error.code != 'invalid_request';
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) {
        return;
      }
      debugPrint('Unexpected identify failure: ${error.runtimeType}');
      setState(() {
        _status = _IdentifyStatus.error;
        _errorTitle = 'Identification failed';
        _errorMessage =
            'The photo could not be identified. Please try again or use '
            'another photo.';
        _errorCanRetryUpload = true;
      });
    }
  }

  static _IdentifyStatus _statusForOutcome(IdentifyOutcome outcome) {
    switch (outcome) {
      case IdentifyOutcome.matched:
        return _IdentifyStatus.matched;
      case IdentifyOutcome.possibleMatches:
        return _IdentifyStatus.possibleMatches;
      case IdentifyOutcome.insufficientEvidence:
        return _IdentifyStatus.insufficientEvidence;
      case IdentifyOutcome.noMatches:
        return _IdentifyStatus.noMatches;
      case IdentifyOutcome.unknown:
        return _IdentifyStatus.unknownOutcome;
    }
  }

  static String _titleForCode(String code) {
    switch (code) {
      case 'invalid_image':
        return 'Image not usable';
      case 'invalid_request':
        return 'Photo could not be sent';
      case 'timeout':
        return 'Identification timed out';
      case 'network_error':
        return 'Connection problem';
      case 'quota_exceeded':
        return 'Usage limit reached';
      case 'ai_error':
        return 'Photo analysis unavailable';
      case 'provider_error':
        return 'Place lookup unavailable';
      case 'provider_timeout':
        return 'Place lookup timed out';
      case 'invalid_response':
        return 'Unexpected response';
      default:
        return 'Identification failed';
    }
  }

  void _reset() {
    _requestId++;
    setState(() {
      _status = _IdentifyStatus.initial;
      _image = null;
      _response = null;
      _errorTitle = null;
      _errorMessage = null;
      _errorCanRetryUpload = false;
    });
  }

  Future<void> _openCandidate(IdentifyMatch match) async {
    if (_detailsOpen) {
      return;
    }
    _detailsOpen = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlaceDetailsScreen(
            providerPlaceId: match.place.providerPlaceId,
            apiClient: _apiClient,
            locationStore: widget.locationStore,
          ),
        ),
      );
    } finally {
      _detailsOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Identify')),
      body: SafeArea(top: false, bottom: false, child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    switch (_status) {
      case _IdentifyStatus.initial:
        return _InitialIdentifyView(
          onCamera: () => _pick(ImageSource.camera),
          onGallery: () => _pick(ImageSource.gallery),
        );
      case _IdentifyStatus.picking:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const CircularProgressIndicator(),
              const SizedBox(height: AppSpacing.md),
              Text(
                _lastPickSource == ImageSource.camera
                    ? 'Opening camera...'
                    : 'Opening gallery...',
              ),
            ],
          ),
        );
      case _IdentifyStatus.preview:
        return _PreviewIdentifyView(
          image: _image!,
          onIdentify: _submit,
          onRetake: () => _pick(ImageSource.camera),
          onReplace: () => _pick(ImageSource.gallery),
          onDiscard: _reset,
        );
      case _IdentifyStatus.uploading:
        return _UploadingIdentifyView(image: _image!);
      case _IdentifyStatus.matched:
        return _buildMatched(context);
      case _IdentifyStatus.possibleMatches:
        return _buildPossible(context);
      case _IdentifyStatus.insufficientEvidence:
        return _buildNoEvidence(context);
      case _IdentifyStatus.noMatches:
        return _buildNoMatches(context);
      case _IdentifyStatus.unknownOutcome:
        return _buildUnknownOutcome(context);
      case _IdentifyStatus.error:
        return _buildError(context);
    }
  }

  Widget _buildMatched(BuildContext context) {
    final IdentifyResponse response = _response!;
    if (response.matches.isEmpty) {
      return _buildNoMatches(context);
    }
    final IdentifyMatch match = response.matches.first;
    return _ResultShell(
      icon: Icons.check_circle_outline,
      title: 'Likely match found',
      message:
          'The photo most likely shows this Tagaytay place. Check the address '
          'and details before visiting.',
      attribution: response.attribution,
      content: <Widget>[
        PlaceCard(
          place: match.place,
          matchReasons: match.matchReasons,
          isFavorite: widget.favoritesStore.isFavorite(
            match.place.providerPlaceId,
          ),
          onFavoriteToggle: () => _toggleFavorite(match.place),
          isSelectedForCompare: widget.compareStore.isSelected(
            match.place.providerPlaceId,
          ),
          onCompareToggle: () => _toggleCompare(match.place),
          onTap: () => _openCandidate(match),
        ),
        const SizedBox(height: AppSpacing.md),
        FilledButton.icon(
          key: const Key('identify-view-details'),
          onPressed: () => _openCandidate(match),
          icon: const Icon(Icons.arrow_forward),
          label: const Text('View place details'),
        ),
      ],
      actions: <Widget>[
        TextButton.icon(
          key: const Key('identify-another'),
          onPressed: _reset,
          icon: const Icon(Icons.add_a_photo_outlined),
          label: const Text('Identify another photo'),
        ),
      ],
    );
  }

  Widget _buildPossible(BuildContext context) {
    final IdentifyResponse response = _response!;
    if (response.matches.isEmpty) {
      return _buildNoMatches(context);
    }
    return _ResultShell(
      icon: Icons.help_outline,
      title: 'Possible matches',
      message:
          'The photo was not clear enough for a confident match. These places '
          'are worth checking, but they are not confirmed identifications.',
      attribution: response.attribution,
      content: <Widget>[
        for (int i = 0; i < response.matches.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          PlaceCard(
            place: response.matches[i].place,
            matchReasons: response.matches[i].matchReasons,
            isFavorite: widget.favoritesStore.isFavorite(
              response.matches[i].place.providerPlaceId,
            ),
            onFavoriteToggle: () => _toggleFavorite(response.matches[i].place),
            isSelectedForCompare: widget.compareStore.isSelected(
              response.matches[i].place.providerPlaceId,
            ),
            onCompareToggle: () => _toggleCompare(response.matches[i].place),
            onTap: () => _openCandidate(response.matches[i]),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        const _UncertaintyNote(),
      ],
      actions: <Widget>[
        FilledButton.icon(
          key: const Key('identify-choose-another'),
          onPressed: () => _pick(ImageSource.gallery),
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('Choose another photo'),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: () => _pick(ImageSource.camera),
          icon: const Icon(Icons.camera_alt_outlined),
          label: const Text('Take a photo'),
        ),
      ],
    );
  }

  Widget _buildNoEvidence(BuildContext context) {
    return _ResultShell(
      icon: Icons.photo_camera_back_outlined,
      title: 'Not enough to go on',
      message:
          'This photo did not show enough readable text or distinctive features '
          'to identify a place in Tagaytay City.',
      content: const <Widget>[_PhotoTips()],
      actions: <Widget>[
        FilledButton.icon(
          key: const Key('identify-choose-another'),
          onPressed: () => _pick(ImageSource.gallery),
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('Choose another photo'),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: () => _pick(ImageSource.camera),
          icon: const Icon(Icons.camera_alt_outlined),
          label: const Text('Take a photo'),
        ),
      ],
    );
  }

  Widget _buildNoMatches(BuildContext context) {
    return _ResultShell(
      icon: Icons.search_off,
      title: 'No Tagaytay place found',
      message:
          'We could not find a suitable place in Tagaytay City from this photo. '
          'It may show a place outside the supported area, or too little of it '
          'may be visible.',
      content: const <Widget>[_PhotoTips()],
      actions: <Widget>[
        FilledButton.icon(
          key: const Key('identify-choose-another'),
          onPressed: () => _pick(ImageSource.gallery),
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('Choose another photo'),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: () => _pick(ImageSource.camera),
          icon: const Icon(Icons.camera_alt_outlined),
          label: const Text('Take a photo'),
        ),
      ],
    );
  }

  Widget _buildUnknownOutcome(BuildContext context) {
    return SingleChildScrollView(
      child: MessageStateView(
        icon: Icons.help_outline,
        title: 'Unexpected identification result',
        message:
            'The backend returned a result this app does not recognize. Try '
            'another photo.',
        action: FilledButton.icon(
          key: const Key('identify-choose-another'),
          onPressed: () => _pick(ImageSource.gallery),
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('Choose another photo'),
        ),
      ),
    );
  }

  Widget _buildError(BuildContext context) {
    return SingleChildScrollView(
      child: MessageStateView(
        icon: Icons.cloud_off_outlined,
        title: _errorTitle ?? 'Identification failed',
        message:
            _errorMessage ?? 'The photo could not be identified. Please retry.',
        action: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (_errorCanRetryUpload && _image != null) ...<Widget>[
              FilledButton.icon(
                key: const Key('identify-retry'),
                onPressed: _submit,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            OutlinedButton.icon(
              key: const Key('identify-choose-another'),
              onPressed: () => _pick(_lastPickSource ?? ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Choose another photo'),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextButton(
              key: const Key('identify-start-over'),
              onPressed: _reset,
              child: const Text('Start over'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InitialIdentifyView extends StatelessWidget {
  const _InitialIdentifyView({required this.onCamera, required this.onGallery});

  final VoidCallback onCamera;
  final VoidCallback onGallery;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: const Icon(
                    Icons.camera_alt_outlined,
                    size: 44,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Identify a Tagaytay place',
                textAlign: TextAlign.center,
                style: text.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Take a photo or choose one from your gallery. The app looks '
                'for visible clues and suggests matching places in Tagaytay '
                'City.',
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              FilledButton.icon(
                key: const Key('identify-camera'),
                onPressed: onCamera,
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Take a photo'),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                key: const Key('identify-gallery'),
                onPressed: onGallery,
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Choose from gallery'),
              ),
              const SizedBox(height: AppSpacing.xl),
              const _HowItWorksCard(),
            ],
          ),
        ),
      ),
    );
  }
}

class _HowItWorksCard extends StatelessWidget {
  const _HowItWorksCard();

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('How it works', style: text.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Your photo is sent to the Tuklas Lokal backend, which looks for '
              'visible text and features, then checks Tagaytay City places. '
              'The app does not save the photo.',
              style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Icon(
                  Icons.location_on_outlined,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Only places inside Tagaytay City are returned.',
                    style: text.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Best results: visible signage, a business name, or a '
              'distinctive landmark in good light.',
              style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewIdentifyView extends StatelessWidget {
  const _PreviewIdentifyView({
    required this.image,
    required this.onIdentify,
    required this.onRetake,
    required this.onReplace,
    required this.onDiscard,
  });

  final PickedPlaceImage image;
  final VoidCallback onIdentify;
  final VoidCallback onRetake;
  final VoidCallback onReplace;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              LocalImagePreview(path: image.path),
              const SizedBox(height: AppSpacing.md),
              Text('Ready to identify', style: text.titleLarge),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'This photo will be analyzed to identify a place in Tagaytay '
                'City. You can retake or replace it before submitting.',
                style: text.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                key: const Key('identify-submit'),
                onPressed: onIdentify,
                icon: const Icon(Icons.search),
                label: const Text('Identify place'),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                key: const Key('identify-retake'),
                onPressed: onRetake,
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Retake photo'),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                key: const Key('identify-replace'),
                onPressed: onReplace,
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Choose another photo'),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextButton(
                key: const Key('identify-discard'),
                onPressed: onDiscard,
                child: const Text('Discard photo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UploadingIdentifyView extends StatelessWidget {
  const _UploadingIdentifyView({required this.image});

  final PickedPlaceImage image;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              LocalImagePreview(path: image.path),
              const SizedBox(height: AppSpacing.lg),
              const LinearProgressIndicator(),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Identifying place...',
                key: const Key('identify-uploading'),
                textAlign: TextAlign.center,
                style: text.titleMedium,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Looking for matching places in Tagaytay City. This can take a '
                'few seconds.',
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Local file preview with a graceful fallback if the image cannot be decoded.
class LocalImagePreview extends StatelessWidget {
  const LocalImagePreview({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('identify-preview'),
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 360),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.file(
        File(path),
        height: 300,
        width: double.infinity,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) {
          return SizedBox(
            height: 220,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(
                    Icons.broken_image_outlined,
                    size: 40,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Preview unavailable',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ResultShell extends StatelessWidget {
  const _ResultShell({
    required this.icon,
    required this.title,
    required this.message,
    required this.content,
    required this.actions,
    this.attribution = const <String>[],
  });

  final IconData icon;
  final String title;
  final String message;
  final List<Widget> content;
  final List<Widget> actions;
  final List<String> attribution;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Icon(icon, size: 30, color: AppColors.primary),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                title,
                textAlign: TextAlign.center,
                style: text.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                message,
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              ...content,
              const SizedBox(height: AppSpacing.lg),
              ...actions,
              if (attribution.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpacing.lg),
                Text(
                  attribution.join('  ·  '),
                  textAlign: TextAlign.center,
                  style: text.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoTips extends StatelessWidget {
  const _PhotoTips();

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('For a better result', style: text.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            for (final String tip in <String>[
              'Include visible signage or a business name.',
              'Show a distinctive landmark or building.',
              'Take a well-lit, closer photo of the place.',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.check,
                        size: 14,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        tip,
                        style: text.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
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

class _UncertaintyNote extends StatelessWidget {
  const _UncertaintyNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(
            Icons.info_outline,
            size: 18,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Photo identification is a best-effort suggestion, not a '
              'guarantee. Open a place to check its details.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
