import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivo_player/core/settings/settings_provider.dart';
import 'package:kivo_player/core/settings/settings_service.dart';
import 'package:kivo_player/platform/seek_sync_samples.dart';
import 'package:kivo_player/platform/television_provider.dart';
import 'package:kivo_player/player/engine/playback_provider.dart';
import 'package:kivo_player/player/engine/video_progress.dart';
import 'package:kivo_player/player/open/video_source.dart';
import 'package:kivo_player/ui/player/keys/player_keys.dart';
import 'package:kivo_player/ui/player/seek/seek_preview.dart';
import 'package:kivo_player/ui/player/state/controls_visibility.dart';
import '../../fakes/fakes.dart';
import '../../helpers/pump_app.dart';

class _TestVideo extends CurrentVideoNotifier {
  @override
  VideoSession build() => const VideoSession(
    playbackPath: '/fixture.mp4',
    displayName: 'Fixture',
    queue: ['/fixture.mp4'],
    index: 0,
  );
}

void main() {
  Future<(ProviderContainer, FakePlaybackEngine)> setup(
    WidgetTester t, {
    bool tv = true,
    FindSeekSyncSample? findSample,
  }) async {
    final engine = FakePlaybackEngine();
    engine.videoSizeValue = (width: 3840, height: 2160);
    addTearDown(engine.dispose);
    final settings = await SettingsService.load(InMemorySettingsStore());
    final c = ProviderContainer(
      overrides: [
        settingsServiceProvider.overrideWithValue(settings),
        playbackEngineProvider.overrideWithValue(engine),
        isTelevisionProvider.overrideWithValue(tv),
        if (findSample != null) ...[
          currentVideoProvider.overrideWith(_TestVideo.new),
          seekSyncSampleProvider.overrideWithValue(findSample),
        ],
      ],
    );
    addTearDown(c.dispose);
    await t.runAsync(() async {
      c.listen(positionProvider, (_, __) {});
      c.listen(durationProvider, (_, __) {});
      engine.emitPosition(const Duration(minutes: 1));
      engine.emitDuration(const Duration(minutes: 10));
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
    await pumpLocalized(
      t,
      const PlayerKeys(child: Scaffold(body: SizedBox.expand())),
      container: c,
    );
    await t.pump();
    return (c, engine);
  }

  testWidgets(
    'without a nearby frame a hold advances its target and seeks once on release',
    (t) async {
      final (c, engine) = await setup(t);
      await t.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      expect(c.read(pendingSeekProvider), const Duration(seconds: 63));
      await t.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      expect(engine.seekCount, 0);
      await t.pump(const Duration(milliseconds: 650));
      expect(c.read(pendingSeekProvider), const Duration(seconds: 69));
      expect(engine.seekCount, 0);
      await t.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await t.pump(const Duration(seconds: 5));
      expect(engine.lastSeek, const Duration(seconds: 69));
      expect(engine.seekCount, 1);
    },
  );

  testWidgets(
    'a hold waits for the previous picture before another fast seek',
    (t) async {
      final (_, engine) = await setup(
        t,
        findSample: (_, target) async =>
            target + const Duration(milliseconds: 500),
      );
      await t.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      expect(engine.lastSeek, const Duration(milliseconds: 63500));
      await t.pump(const Duration(milliseconds: 450));
      expect(engine.seekCount, 1);
      engine.emitVideoProgress(
        const VideoProgress(
          position: Duration(milliseconds: 63500),
          videoPosition: Duration(milliseconds: 63500),
          sampledAt: Duration(milliseconds: 470),
          seeking: true,
        ),
      );
      await t.pump(const Duration(milliseconds: 200));
      expect(engine.seekCount, 1);
      engine.emitVideoProgress(
        const VideoProgress(
          position: Duration(milliseconds: 63500),
          videoPosition: Duration(milliseconds: 63500),
          sampledAt: Duration(milliseconds: 670),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(engine.lastSeek, const Duration(milliseconds: 72500));
      expect(engine.seekCount, 2);
      await t.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await t.pump(const Duration(seconds: 5));
      expect(engine.seekCount, 2);
    },
  );

  testWidgets('a fast tap reuses its lookup and rejects a distant keyframe', (
    t,
  ) async {
    final lookup = Completer<Duration?>();
    var requests = 0;
    final (_, engine) = await setup(
      t,
      findSample: (_, _) {
        requests++;
        return lookup.future;
      },
    );
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(engine.seekCount, 0);
    lookup.complete(const Duration(milliseconds: 63751));
    await t.pump(const Duration(seconds: 2));
    expect(engine.lastSeek, const Duration(seconds: 63));
    expect(requests, 1);
  });

  testWidgets('changing focus or revealing controls stops a held TV seek', (
    t,
  ) async {
    final (c, engine) = await setup(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    expect(c.read(pendingSeekProvider), const Duration(seconds: 57));
    c.read(controlsVisibleProvider.notifier).show();
    await t.pump(const Duration(seconds: 2));
    expect(engine.seekCount, 0);
    await t.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    c.read(controlsVisibleProvider.notifier).hide();
    await t.pump(const Duration(seconds: 2));
    expect(engine.seekCount, 0);
    expect(c.read(pendingSeekProvider), isNull);
  });

  testWidgets('a late keyframe cannot seek after the controls take focus', (
    t,
  ) async {
    final lookup = Completer<Duration?>();
    final (c, engine) = await setup(t, findSample: (_, _) => lookup.future);
    await t.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    c.read(controlsVisibleProvider.notifier).show();
    lookup.complete(const Duration(milliseconds: 63500));
    await t.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(const Duration(seconds: 4));
    expect(engine.seekCount, 0);
    expect(c.read(pendingSeekProvider), isNull);
  });

  testWidgets('phone keyboard keeps the existing ten-second skip', (t) async {
    final (_, engine) = await setup(t, tv: false);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(engine.lastSeek, const Duration(seconds: 70));
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets(
    'rapid TV taps accumulate while the decoder reports the old position',
    (t) async {
      final (_, engine) = await setup(t);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(engine.lastSeek, const Duration(seconds: 66));
      await t.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('suspending the TV stops seeking even if key-up never arrives', (
    t,
  ) async {
    final (_, engine) = await setup(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump(const Duration(seconds: 3));
    expect(engine.seekCount, 0);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await t.pump(const Duration(seconds: 2));
    expect(engine.seekCount, 0);
  });
}
