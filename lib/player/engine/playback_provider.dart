import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'playback_engine.dart';
import 'video_progress.dart';

final playbackEngineProvider = Provider<PlaybackEngine>((ref) {
  throw UnimplementedError('playbackEngineProvider must be overridden');
});

final positionProvider = StreamProvider<Duration>((ref) {
  return ref.watch(playbackEngineProvider).positionStream;
});

final videoProgressProvider = StreamProvider<VideoProgress>((ref) {
  return ref.watch(playbackEngineProvider).videoProgressStream;
});

final durationProvider = StreamProvider<Duration>((ref) {
  return ref.watch(playbackEngineProvider).durationStream;
});

final playingProvider = StreamProvider<bool>((ref) {
  return ref.watch(playbackEngineProvider).playingStream;
});

final bufferingProvider = StreamProvider<bool>((ref) {
  return ref.watch(playbackEngineProvider).bufferingStream;
});

final completedProvider = StreamProvider<bool>((ref) {
  return ref.watch(playbackEngineProvider).completedStream;
});

final currentSubtitleTrackProvider = StreamProvider<MediaTrack?>((ref) {
  return ref.watch(playbackEngineProvider).currentSubtitleTrackStream;
});
