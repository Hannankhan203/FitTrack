import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../core/constants/app_spacing.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_iconography.dart';
import '../domain/exercise_media.dart';

/// Playback status reported by an [ExerciseVideoPlayerHandle].
final class ExerciseVideoPlaybackSnapshot {
  const ExerciseVideoPlaybackSnapshot({
    this.isInitialized = false,
    this.isPlaying = false,
    this.isBuffering = false,
    this.isMuted = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.aspectRatio = 16 / 9,
    this.errorDescription,
  });

  final bool isInitialized;
  final bool isPlaying;
  final bool isBuffering;
  final bool isMuted;
  final Duration position;
  final Duration duration;
  final double aspectRatio;
  final String? errorDescription;

  bool get hasError =>
      errorDescription != null && errorDescription!.trim().isNotEmpty;

  bool get isCompleted =>
      isInitialized &&
      duration > Duration.zero &&
      !isPlaying &&
      position >= duration - const Duration(milliseconds: 250);
}

/// Abstract playback handle so [ExerciseVideoPlayerCard] manages initialization,
/// play/pause/resume/replay, mute, and guaranteed disposal cleanly across real
/// `video_player` controllers and deterministic unit/widget test fakes.
abstract class ExerciseVideoPlayerHandle extends ChangeNotifier {
  ExerciseVideoPlaybackSnapshot get snapshot;

  Future<void> initialize();

  Future<void> play();

  Future<void> pause();

  Future<void> seekTo(Duration position);

  Future<void> setVolume(double volume);

  Widget buildVideoSurface(BuildContext context);

  @override
  Future<void> dispose();
}

/// Factory creating playback handles for network or device-local video sources.
abstract interface class ExerciseVideoPlayerBackend {
  ExerciseVideoPlayerHandle createNetworkPlayer(Uri uri);

  ExerciseVideoPlayerHandle createFilePlayer(String absoluteFilePath);
}

/// Default `video_player` backend (BSD-3-Clause first-party Flutter plugin).
class FlutterVideoPlayerBackend implements ExerciseVideoPlayerBackend {
  const FlutterVideoPlayerBackend();

  @override
  ExerciseVideoPlayerHandle createNetworkPlayer(Uri uri) =>
      _FlutterVideoPlayerHandle(VideoPlayerController.networkUrl(uri));

  @override
  ExerciseVideoPlayerHandle createFilePlayer(String absoluteFilePath) =>
      _FlutterVideoPlayerHandle(
        VideoPlayerController.file(File(absoluteFilePath)),
      );
}

class _FlutterVideoPlayerHandle extends ExerciseVideoPlayerHandle {
  _FlutterVideoPlayerHandle(this._controller) {
    _controller.addListener(_onControllerChanged);
  }

  final VideoPlayerController _controller;
  bool _disposed = false;
  ExerciseVideoPlaybackSnapshot _snapshot =
      const ExerciseVideoPlaybackSnapshot();

  @override
  ExerciseVideoPlaybackSnapshot get snapshot => _snapshot;

  void _onControllerChanged() {
    if (_disposed) return;
    final value = _controller.value;
    final rawRatio = value.aspectRatio;
    final safeRatio = rawRatio.isFinite && rawRatio > 0.25 && rawRatio < 4.0
        ? rawRatio
        : 16 / 9;
    _snapshot = ExerciseVideoPlaybackSnapshot(
      isInitialized: value.isInitialized,
      isPlaying: value.isPlaying,
      isBuffering: value.isBuffering,
      isMuted: value.volume <= 0.001,
      position: value.position,
      duration: value.duration,
      aspectRatio: safeRatio,
      errorDescription: value.hasError ? value.errorDescription : null,
    );
    notifyListeners();
  }

  @override
  Future<void> initialize() async {
    await _controller.initialize();
    _onControllerChanged();
  }

  @override
  Future<void> play() => _controller.play();

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> seekTo(Duration position) => _controller.seekTo(position);

  @override
  Future<void> setVolume(double volume) => _controller.setVolume(volume);

  @override
  Widget buildVideoSurface(BuildContext context) => VideoPlayer(_controller);

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _controller.removeListener(_onControllerChanged);
    await _controller.dispose();
    super.dispose();
  }
}

/// Source descriptor rendered by [ExerciseVideoPlayerCard].
sealed class ExerciseVideoSource {
  const ExerciseVideoSource();
}

/// Verified online built-in exercise demonstration video (lazy-loaded on demand).
final class OnlineDemonstrationVideoSource extends ExerciseVideoSource {
  const OnlineDemonstrationVideoSource(this.video);

  final ExerciseDemonstrationVideo video;
}

/// Device-local custom exercise video file already verified for ownership and
/// file presence.
final class LocalFileVideoSource extends ExerciseVideoSource {
  const LocalFileVideoSource({
    required this.absolutePath,
    required this.attachment,
  });

  final String absolutePath;
  final CustomExerciseVideoAttachment attachment;
}

/// Reusable, lazy-loading video player card with explicit online/offline,
/// loading, playback, pause/resume, replay, missing-file, and error states.
///
/// Never initializes more than one controller at a time and always disposes its
/// controller on source change or widget disposal.
class ExerciseVideoPlayerCard extends StatefulWidget {
  const ExerciseVideoPlayerCard({
    required this.source,
    required this.keyPrefix,
    this.backend,
    this.autoLoad = false,
    this.isOffline = false,
    super.key,
  });

  final ExerciseVideoSource source;
  final String keyPrefix;
  final ExerciseVideoPlayerBackend? backend;

  /// False by default so online videos are never automatically downloaded.
  final bool autoLoad;

  /// Optional hint when the caller knows the device is offline (for example in
  /// tests or offline flows).
  final bool isOffline;

  @override
  State<ExerciseVideoPlayerCard> createState() =>
      _ExerciseVideoPlayerCardState();
}

enum _VideoLoadPhase { idle, loading, ready, offline, unavailable, error }

class _ExerciseVideoPlayerCardState extends State<ExerciseVideoPlayerCard> {
  ExerciseVideoPlayerHandle? _handle;
  _VideoLoadPhase _phase = _VideoLoadPhase.idle;
  String? _errorMessage;
  int _loadGeneration = 0;
  bool _isLoading = false;
  final Set<ExerciseVideoPlayerHandle> _pendingDisposals = {};

  ExerciseVideoPlayerBackend get _backend =>
      widget.backend ?? const FlutterVideoPlayerBackend();

  bool get _isOnlineSource => widget.source is OnlineDemonstrationVideoSource;

  String get _sourceIdentity => switch (widget.source) {
    OnlineDemonstrationVideoSource(:final video) =>
      'online:${video.exerciseId}:${video.mediaUrl}',
    LocalFileVideoSource(:final absolutePath, :final attachment) =>
      'local:${attachment.mediaId}:$absolutePath',
  };

  @override
  void initState() {
    super.initState();
    if (widget.autoLoad) {
      unawaited(_loadVideo(autoPlay: false));
    }
  }

  @override
  void didUpdateWidget(covariant ExerciseVideoPlayerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIdentity = switch (oldWidget.source) {
      OnlineDemonstrationVideoSource(:final video) =>
        'online:${video.exerciseId}:${video.mediaUrl}',
      LocalFileVideoSource(:final absolutePath, :final attachment) =>
        'local:${attachment.mediaId}:$absolutePath',
    };
    if (oldIdentity != _sourceIdentity) {
      _isLoading = false;
      unawaited(_disposeHandle());
      _phase = _VideoLoadPhase.idle;
      _errorMessage = null;
      if (widget.autoLoad) {
        unawaited(_loadVideo(autoPlay: false));
      }
      return;
    }
    if (oldWidget.isOffline &&
        !widget.isOffline &&
        _phase == _VideoLoadPhase.offline) {
      _phase = _VideoLoadPhase.idle;
      _errorMessage = null;
      if (widget.autoLoad) {
        unawaited(_loadVideo(autoPlay: false));
      }
      return;
    }
    if (!oldWidget.autoLoad &&
        widget.autoLoad &&
        _phase == _VideoLoadPhase.idle) {
      unawaited(_loadVideo(autoPlay: false));
    }
  }

  @override
  void dispose() {
    _loadGeneration++;
    _isLoading = false;
    final handle = _handle;
    _handle = null;
    if (handle != null) {
      handle.removeListener(_onHandleChanged);
      unawaited(handle.dispose());
    }
    super.dispose();
  }

  Future<void> _disposeHandle({bool bumpGeneration = true}) async {
    if (bumpGeneration) {
      _loadGeneration++;
    }
    final handle = _handle;
    _handle = null;
    if (handle != null) {
      handle.removeListener(_onHandleChanged);
      await handle.dispose();
    }
  }

  void _disposeHandleDeferred(ExerciseVideoPlayerHandle handle) {
    if (!_pendingDisposals.add(handle)) return;
    scheduleMicrotask(() {
      _pendingDisposals.remove(handle);
      unawaited(handle.dispose());
    });
  }

  void _onHandleChanged() {
    if (!mounted) return;
    final current = _handle;
    if (current == null) return;
    final snap = current.snapshot;
    if (snap.hasError && _phase != _VideoLoadPhase.error) {
      final message = _friendlyPlaybackError(snap.errorDescription);
      _loadGeneration++;
      _isLoading = false;
      _handle = null;
      current.removeListener(_onHandleChanged);
      _disposeHandleDeferred(current);
      setState(() {
        _phase = _VideoLoadPhase.error;
        _errorMessage = message;
      });
      return;
    }
    setState(() {});
  }

  Future<void> _loadVideo({required bool autoPlay}) async {
    if (_isLoading || _phase == _VideoLoadPhase.loading) return;
    _isLoading = true;
    final generation = ++_loadGeneration;

    try {
      await _disposeHandle(bumpGeneration: false);
      if (!mounted || generation != _loadGeneration) return;

      if (_isOnlineSource && widget.isOffline) {
        setState(() {
          _phase = _VideoLoadPhase.offline;
          _errorMessage =
              'This demonstration video requires an internet connection. Offline movement diagrams and written instructions remain available.';
        });
        return;
      }

      ExerciseVideoPlayerHandle? handle;
      switch (widget.source) {
        case OnlineDemonstrationVideoSource(:final video):
          final uri = video.resolvedUri;
          if (uri == null) {
            setState(() {
              _phase = _VideoLoadPhase.unavailable;
              _errorMessage =
                  'This demonstration video reference is currently unavailable.';
            });
            return;
          }
          handle = _backend.createNetworkPlayer(uri);
        case LocalFileVideoSource(:final absolutePath):
          if (kIsWeb && widget.backend == null) {
            setState(() {
              _phase = _VideoLoadPhase.unavailable;
              _errorMessage =
                  'Local video file playback is supported on mobile and desktop apps.';
            });
            return;
          }
          handle = _backend.createFilePlayer(absolutePath);
      }

      if (!mounted || generation != _loadGeneration) {
        await handle.dispose();
        return;
      }

      setState(() {
        _handle = handle;
        _phase = _VideoLoadPhase.loading;
        _errorMessage = null;
      });
      handle.addListener(_onHandleChanged);

      try {
        await handle.initialize();
        if (!mounted || generation != _loadGeneration) {
          return;
        }
        if (handle.snapshot.hasError) {
          final message = _friendlyPlaybackError(
            handle.snapshot.errorDescription,
          );
          await _disposeHandle(bumpGeneration: false);
          if (!mounted || generation != _loadGeneration) return;
          setState(() {
            _phase = _VideoLoadPhase.error;
            _errorMessage = message;
          });
          return;
        }
        setState(() => _phase = _VideoLoadPhase.ready);
        if (autoPlay) {
          await handle.play();
        }
      } on SocketException {
        if (!mounted || generation != _loadGeneration) return;
        await _disposeHandle(bumpGeneration: false);
        if (!mounted || generation != _loadGeneration) return;
        setState(() {
          _phase = _VideoLoadPhase.offline;
          _errorMessage =
              'Unable to reach the demonstration video while offline. Check your connection and retry.';
        });
      } on Object catch (error) {
        if (!mounted || generation != _loadGeneration) return;
        final lowered = error.toString().toLowerCase();
        final looksOffline =
            _isOnlineSource &&
            (lowered.contains('socket') ||
                lowered.contains('network') ||
                lowered.contains('offline') ||
                lowered.contains('host lookup'));
        await _disposeHandle(bumpGeneration: false);
        if (!mounted || generation != _loadGeneration) return;
        setState(() {
          _phase = looksOffline
              ? _VideoLoadPhase.offline
              : _VideoLoadPhase.error;
          _errorMessage = looksOffline
              ? 'Unable to reach the demonstration video while offline. Check your connection and retry.'
              : _friendlyPlaybackError(error.toString());
        });
      }
    } finally {
      if (generation == _loadGeneration) {
        _isLoading = false;
      }
    }
  }

  String _friendlyPlaybackError(String? raw) {
    final text = (raw ?? '').toLowerCase();
    if (text.contains('format') ||
        text.contains('codec') ||
        text.contains('unsupported')) {
      return 'This device could not decode the video format. The movement diagram and written instructions remain available.';
    }
    if (_isOnlineSource) {
      return 'Could not play this online demonstration video right now. You can retry when connected.';
    }
    return 'Could not play this local video file. The file may be corrupted or in an unsupported codec.';
  }

  Future<void> _togglePlayPause() async {
    final handle = _handle;
    if (handle == null) {
      await _loadVideo(autoPlay: true);
      return;
    }
    final snap = handle.snapshot;
    if (snap.isPlaying) {
      await handle.pause();
    } else if (snap.isCompleted) {
      await handle.seekTo(Duration.zero);
      await handle.play();
    } else {
      await handle.play();
    }
  }

  Future<void> _replay() async {
    final handle = _handle;
    if (handle == null) {
      await _loadVideo(autoPlay: true);
      return;
    }
    await handle.seekTo(Duration.zero);
    await handle.play();
  }

  Future<void> _toggleMute() async {
    final handle = _handle;
    if (handle == null) return;
    await handle.setVolume(handle.snapshot.isMuted ? 1.0 : 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prefix = widget.keyPrefix;
    final snap = _handle?.snapshot ?? const ExerciseVideoPlaybackSnapshot();

    return DecoratedBox(
      key: Key('${prefix}_card'),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadii.control),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeaderBadges(context),
            const SizedBox(height: AppSpacing.sm),
            _buildViewport(context, snap),
            if (_phase == _VideoLoadPhase.ready && _handle != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _buildControls(context, snap),
            ],
            const SizedBox(height: AppSpacing.sm),
            _buildMetadataFooter(context),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderBadges(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prefix = widget.keyPrefix;

    return switch (widget.source) {
      OnlineDemonstrationVideoSource(:final video) => Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _CompactMediaBadge(
            key: Key('${prefix}_online_badge'),
            icon: Icons.cloud_outlined,
            label: 'Online-only video',
            background: colors.secondaryContainer,
            foreground: colors.onSecondaryContainer,
          ),
          _CompactMediaBadge(
            icon: Icons.video_file_outlined,
            label: video.formatLabel,
            background: colors.surfaceContainerHighest,
            foreground: colors.onSurfaceVariant,
          ),
          _CompactMediaBadge(
            key: Key('${prefix}_license_badge'),
            icon: Icons.gavel_outlined,
            label: video.license.licenseName,
            background: colors.surfaceContainerHighest,
            foreground: colors.onSurfaceVariant,
          ),
        ],
      ),
      LocalFileVideoSource(:final attachment) => Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _CompactMediaBadge(
            key: Key('${prefix}_local_badge'),
            icon: Icons.smartphone_outlined,
            label: 'Saved on this device · Offline ready',
            background: colors.primaryContainer,
            foreground: colors.onPrimaryContainer,
          ),
          _CompactMediaBadge(
            icon: Icons.storage_outlined,
            label: attachment.formattedFileSize,
            background: colors.surfaceContainerHighest,
            foreground: colors.onSurfaceVariant,
          ),
        ],
      ),
    };
  }

  Widget _buildViewport(
    BuildContext context,
    ExerciseVideoPlaybackSnapshot snap,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prefix = widget.keyPrefix;

    switch (_phase) {
      case _VideoLoadPhase.idle:
        return Container(
          key: Key('${prefix}_idle_placeholder'),
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: AppColors.darkSurface,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(
                  Icons.play_circle_outline_rounded,
                  size: 44,
                  color: AppColors.electricLime,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                _isOnlineSource
                    ? 'On-demand human demonstration video'
                    : 'Local custom demonstration video',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                _isOnlineSource
                    ? 'Not downloaded until you tap Load & play. Requires an internet connection.'
                    : 'Stored privately on this device. Tap Load & play to watch offline.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Colors.white70,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                key: Key('${prefix}_load_button'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(
                    AppSizes.minimumTapTarget,
                    AppSizes.minimumTapTarget,
                  ),
                ),
                onPressed: () => _loadVideo(autoPlay: true),
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Load & play video'),
              ),
            ],
          ),
        );

      case _VideoLoadPhase.loading:
        return Container(
          key: Key('${prefix}_loading'),
          padding: const EdgeInsets.all(AppSpacing.xl),
          decoration: BoxDecoration(
            color: AppColors.darkSurface,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox.square(
                dimension: 28,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                _isOnlineSource
                    ? 'Loading online demonstration video…'
                    : 'Loading local video…',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Colors.white70,
                ),
              ),
            ],
          ),
        );

      case _VideoLoadPhase.offline:
      case _VideoLoadPhase.unavailable:
      case _VideoLoadPhase.error:
        final icon = switch (_phase) {
          _VideoLoadPhase.offline => Icons.wifi_off_rounded,
          _VideoLoadPhase.unavailable => Icons.videocam_off_outlined,
          _ => Icons.error_outline_rounded,
        };
        final stateKey = switch (_phase) {
          _VideoLoadPhase.offline => Key('${prefix}_offline_state'),
          _VideoLoadPhase.unavailable => Key('${prefix}_unavailable_state'),
          _ => Key('${prefix}_error_state'),
        };
        final heading = switch (_phase) {
          _VideoLoadPhase.offline => 'Online video unavailable offline',
          _VideoLoadPhase.unavailable => 'Video unavailable',
          _ => 'Playback error',
        };
        return Container(
          key: stateKey,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(
                  icon,
                  size: AppIconSizes.large,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                heading,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  _errorMessage!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              if (_phase != _VideoLoadPhase.unavailable) ...[
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  key: Key('${prefix}_retry_button'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      AppSizes.minimumTapTarget,
                      AppSizes.minimumTapTarget,
                    ),
                  ),
                  onPressed: () => _loadVideo(autoPlay: true),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry'),
                ),
              ],
            ],
          ),
        );

      case _VideoLoadPhase.ready:
        final handle = _handle;
        if (handle == null) return const SizedBox.shrink();
        return ClipRRect(
          borderRadius: BorderRadius.circular(AppRadii.control),
          child: ColoredBox(
            color: Colors.black,
            child: AspectRatio(
              aspectRatio: snap.aspectRatio,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Semantics(
                    key: Key('${prefix}_surface'),
                    label: 'Exercise demonstration video player',
                    child: handle.buildVideoSurface(context),
                  ),
                  if (snap.isBuffering)
                    const Positioned.fill(
                      child: ColoredBox(
                        color: Color(0x55000000),
                        child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
    }
  }

  Widget _buildControls(
    BuildContext context,
    ExerciseVideoPlaybackSnapshot snap,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prefix = widget.keyPrefix;
    final totalMs = snap.duration.inMilliseconds;
    final posMs = snap.position.inMilliseconds.clamp(0, totalMs > 0 ? totalMs : 0);
    final progress = totalMs > 0 ? posMs / totalMs : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 4,
            backgroundColor: colors.surfaceContainerHighest,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  key: Key('${prefix}_play_pause_button'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(
                      AppSizes.minimumTapTarget,
                      AppSizes.minimumTapTarget,
                    ),
                  ),
                  onPressed: _togglePlayPause,
                  icon: Icon(
                    snap.isPlaying
                        ? Icons.pause_rounded
                        : snap.isCompleted
                        ? Icons.replay_rounded
                        : Icons.play_arrow_rounded,
                  ),
                  label: Text(
                    snap.isPlaying
                        ? 'Pause'
                        : snap.isCompleted
                        ? 'Replay'
                        : snap.position > Duration.zero
                        ? 'Resume'
                        : 'Play',
                  ),
                ),
                OutlinedButton.icon(
                  key: Key('${prefix}_replay_button'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      AppSizes.minimumTapTarget,
                      AppSizes.minimumTapTarget,
                    ),
                  ),
                  onPressed: _replay,
                  icon: const Icon(Icons.replay_rounded),
                  label: const Text('Replay'),
                ),
                IconButton(
                  key: Key('${prefix}_mute_button'),
                  tooltip: snap.isMuted ? 'Unmute video' : 'Mute video',
                  onPressed: _toggleMute,
                  icon: Icon(
                    snap.isMuted
                        ? Icons.volume_off_outlined
                        : Icons.volume_up_outlined,
                  ),
                ),
              ],
            ),
            Text(
              '${_formatDuration(snap.position)} / ${_formatDuration(snap.duration)}',
              key: Key('${prefix}_time_label'),
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMetadataFooter(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prefix = widget.keyPrefix;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    return switch (widget.source) {
      OnlineDemonstrationVideoSource(:final video) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Source & credit: ${video.license.attributionText}',
            key: Key('${prefix}_attribution'),
            style: muted,
          ),
          if (video.notes != null && video.notes!.trim().isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(video.notes!, style: muted),
          ],
        ],
      ),
      LocalFileVideoSource(:final attachment) => Text(
        '${attachment.fileName} · Private device-local file (not uploaded to cloud).',
        key: Key('${prefix}_local_caption'),
        style: muted,
      ),
    };
  }
}

class _CompactMediaBadge extends StatelessWidget {
  const _CompactMediaBadge({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    super.key,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(AppRadii.control),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Icon(icon, size: AppIconSizes.small, color: foreground),
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

String _formatDuration(Duration duration) {
  final totalSeconds = duration.inSeconds.clamp(0, 35999);
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
