import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/settings/settings_provider.dart';
import '../../platform/device_controls_provider.dart';
import '../../platform/seek_sync_samples.dart';
import '../engine/playback_provider.dart';
import '../loop/ab_loop.dart';
import '../open/video_source.dart';
import 'gesture_math.dart';

final volumePercentProvider = StateProvider<double>((ref) => 100);
final volumeGestureActiveProvider = StateProvider<bool>((ref) => false);
final rateProvider = StateProvider<double>((ref) => 1.0);
final restartRequestProvider = StateProvider<int>((ref) => 0);

final playerControllerProvider = Provider<PlayerController>(
  (ref) => PlayerController(ref),
);

class PlayerController {
  final Ref _ref;
  PlayerController(this._ref) {
    _ref.onDispose(() => _seekRequest++);
  }

  int _seekRequest = 0;
  (VideoSession?, Duration)? _pendingShortcut;
  static const shortcutTolerance = Duration(milliseconds: 750);

  void togglePlayPause() {
    final playing = _ref.read(playingProvider).value ?? false;
    final engine = _ref.read(playbackEngineProvider);
    playing ? engine.pause() : engine.play();
  }

  void skipBy(int seconds) {
    final pos = _ref.read(positionProvider).value ?? Duration.zero;
    final total = _ref.read(durationProvider).value ?? Duration.zero;
    seekTo(clampSeek(pos, Duration(seconds: seconds), total));
  }

  void seekTo(Duration p) {
    _seekRequest++;
    _pendingShortcut = null;
    // A user seek outside the active A-B range dissolves the loop — every
    // user-initiated seek funnels through here (seek bar, skips, gestures).
    _ref.read(abLoopProvider.notifier).userSeeked(p);
    _ref.read(playbackEngineProvider).seek(p);
  }

  Future<void> shortcutSkipBy(int seconds) async {
    final session = _ref.read(currentVideoProvider);
    final pending = _pendingShortcut;
    final from = pending != null && pending.$1 == session
        ? pending.$2
        : _ref.read(positionProvider).valueOrNull ?? Duration.zero;
    final total = _ref.read(durationProvider).valueOrNull ?? Duration.zero;
    final target = clampSeek(from, Duration(seconds: seconds), total);
    final request = (session, target);
    _pendingShortcut = request;
    await seekShortcut(target, from: from);
    if (identical(_pendingShortcut, request)) _pendingShortcut = null;
  }

  /// Uses a nearby sync sample when it still moves in the requested direction.
  /// A held remote can ask for a preview only and commit its final target later.
  Future<Duration?> seekShortcut(
    Duration target, {
    required Duration from,
    bool exactFallback = true,
    bool Function()? isCurrent,
  }) async {
    final request = ++_seekRequest;
    final session = _ref.read(currentVideoProvider);
    final total = _ref.read(durationProvider).valueOrNull ?? Duration.zero;
    final size = _ref.read(playbackEngineProvider).videoSize;
    final sample =
        session == null ||
            size == null ||
            size.width * size.height <= 1920 * 1080 ||
            target <= Duration.zero ||
            target >= total ||
            _ref.read(abLoopProvider) != null
        ? null
        : await _ref.read(seekSyncSampleProvider)(session.playbackPath, target);
    if (request != _seekRequest ||
        isCurrent?.call() == false ||
        session != _ref.read(currentVideoProvider)) {
      return null;
    }
    // media_kit truncates seeks to milliseconds. Round up so an exact seek
    // stays on or after the indexed frame, including fractional timestamps.
    final candidate = sample == null
        ? null
        : Duration(milliseconds: (sample.inMicroseconds + 999) ~/ 1000);
    if (candidate != null &&
        _ref.read(abLoopProvider) == null &&
        candidate >= Duration.zero &&
        candidate < total &&
        target != from &&
        (target > from ? candidate > from : candidate < from) &&
        (candidate - target).abs() <= shortcutTolerance) {
      seekTo(candidate);
      return candidate;
    }
    if (!exactFallback) return null;
    seekTo(target);
    return target;
  }

  double get currentRate => _ref.read(rateProvider);

  void setRate(double rate) {
    final max = _ref.read(settingsProvider).holdRightMax;
    final clamped = clampRate(round2(rate), 0.25, max);
    _ref.read(playbackEngineProvider).setRate(clamped);
    _ref.read(rateProvider.notifier).state = clamped;
  }

  double get currentVolumePercent => _ref.read(volumePercentProvider);

  void setVolumePercent(double percent) {
    final boost = _ref.read(settingsProvider).volumeBoostMax.toDouble();
    final v = percent.clamp(0.0, boost);
    final m = volumeMapping(v, boost);
    _ref.read(deviceControlsProvider).setSystemVolume(m.system01);
    _ref.read(playbackEngineProvider).setVolume(m.playerPercent);
    _ref.read(volumePercentProvider.notifier).state = v;
  }

  void setBrightness(double v01) =>
      _ref.read(deviceControlsProvider).setBrightness(v01.clamp(0.0, 1.0));
}
