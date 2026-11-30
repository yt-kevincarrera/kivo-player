import 'package:kivo_player/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kivo_player/core/settings/settings_provider.dart';
import 'package:kivo_player/core/settings/settings_service.dart';
import 'package:kivo_player/player/engine/playback_provider.dart';
import 'package:kivo_player/player/control/player_controller.dart';
import 'package:kivo_player/platform/device_controls_provider.dart';
import 'package:kivo_player/platform/interfaces/device_controls.dart';
import 'package:kivo_player/platform/seek_sync_samples.dart';
import 'package:kivo_player/player/open/video_source.dart';
import 'package:kivo_player/ui/player/state/controls_visibility.dart';
import 'package:kivo_player/ui/player/state/orientation_state.dart';
import 'package:kivo_player/ui/player/gestures/player_gestures.dart';
import '../../fakes/fakes.dart';

class NoopControls implements DeviceControls {
  @override
  Future<double> currentBrightness() async => 0.5;
  @override
  Future<void> setBrightness(double v) async {}
  @override
  Future<double> currentVolume() async => 0.5;
  @override
  Future<void> setSystemVolume(double v) async {}
  @override
  Future<void> setOrientation(List<DeviceOrientationLock> o) async {}
  @override
  Future<void> keepAwake(bool on) async {}
  @override
  Future<void> setImmersive(bool on) async {}
  @override
  Future<void> resetBrightness() async {}
  @override
  Stream<double> get systemVolumeStream => const Stream<double>.empty();
  @override
  Future<void> setVolumeKeyInterception(bool on) async {}
}

class _TestVideo extends CurrentVideoNotifier {
  @override
  VideoSession build() => const VideoSession(
    playbackPath: '/high-resolution.mp4',
    displayName: 'Fixture',
    queue: ['/high-resolution.mp4'],
    index: 0,
  );
}

void main() {
  testWidgets('single tap toggles controls visibility', (tester) async {
    final engine = FakePlaybackEngine();
    addTearDown(engine.dispose);
    final s = await SettingsService.load(InMemorySettingsStore());
    final c = ProviderContainer(
      overrides: [
        settingsServiceProvider.overrideWithValue(s),
        playbackEngineProvider.overrideWithValue(engine),
        deviceControlsProvider.overrideWithValue(NoopControls()),
      ],
    );
    addTearDown(c.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
          locale: Locale('es'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: PlayerGestures(child: SizedBox.expand())),
        ),
      ),
    );

    expect(c.read(controlsVisibleProvider), false);
    await tester.tap(find.byType(PlayerGestures));
    // onTap fires after the double-tap timeout (~300ms) when onDoubleTap is also registered.
    await tester.pump(const Duration(milliseconds: 500));
    expect(c.read(controlsVisibleProvider), true);
    // Drain the auto-hide timer (controlsAutoHideMs = 3000ms default).
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('double tap advances to an in-range 4K keyframe', (tester) async {
    final engine = FakePlaybackEngine()
      ..videoSizeValue = (width: 3840, height: 2160);
    addTearDown(engine.dispose);
    final s = await SettingsService.load(InMemorySettingsStore());
    final c = ProviderContainer(
      overrides: [
        settingsServiceProvider.overrideWithValue(s),
        playbackEngineProvider.overrideWithValue(engine),
        deviceControlsProvider.overrideWithValue(NoopControls()),
        currentVideoProvider.overrideWith(_TestVideo.new),
        seekSyncSampleProvider.overrideWithValue((path, target) async {
          expect(path, '/high-resolution.mp4');
          expect(target, const Duration(seconds: 70));
          return target + const Duration(milliseconds: 750);
        }),
      ],
    );
    // No addTearDown(c.dispose) here: this test disposes c explicitly before the
    // final pump (to cancel timers), so a teardown dispose would double-dispose.

    // Seed position and duration via runAsync so stream events resolve in real async
    // context before pumpWidget hooks into fake_async.
    await tester.runAsync(() async {
      c.listen(positionProvider, (_, __) {});
      c.listen(durationProvider, (_, __) {});
      engine.emitDuration(const Duration(minutes: 10));
      engine.emitPosition(const Duration(minutes: 1));
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
          locale: Locale('es'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: PlayerGestures(child: SizedBox.expand())),
        ),
      ),
    );
    await tester.pump(); // settle initial frame

    final box = tester.getRect(find.byType(PlayerGestures));
    final right = Offset(box.right - 40, box.center.dy);
    await tester.tapAt(right);
    await tester.pump(const Duration(milliseconds: 50)); // settle first tap
    await tester.tapAt(right); // second tap → double tap fires
    await tester.pump(const Duration(milliseconds: 50));
    expect(engine.lastSeek, const Duration(milliseconds: 70750));
    // Dispose container to cancel HUD/controls timers before framework cleanup.
    c.dispose();
    await tester.pump();
  });

  Future<ProviderContainer> pumpGestures(WidgetTester tester) async {
    final engine = FakePlaybackEngine();
    addTearDown(engine.dispose);
    final s = await SettingsService.load(InMemorySettingsStore());
    final c = ProviderContainer(
      overrides: [
        settingsServiceProvider.overrideWithValue(s),
        playbackEngineProvider.overrideWithValue(engine),
        deviceControlsProvider.overrideWithValue(NoopControls()),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
          locale: Locale('es'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: PlayerGestures(child: SizedBox.expand())),
        ),
      ),
    );
    await tester.pump();
    return c;
  }

  /// A point in the center band, clear of the inert strip at the bottom.
  Offset upperCenter(Rect box) =>
      Offset(box.center.dx, box.top + box.height * 0.25);

  testWidgets('center swipe UP rotates portrait→landscape', (tester) async {
    final c = await pumpGestures(tester);
    expect(c.read(orientationProvider), DeviceOrientationLock.portrait);
    final box = tester.getRect(find.byType(PlayerGestures));
    await tester.dragFrom(upperCenter(box), const Offset(0, -140));
    await tester.pump(
      const Duration(milliseconds: 400),
    ); // drain the double-tap countdown
    expect(c.read(orientationProvider), DeviceOrientationLock.landscape);
  });

  testWidgets('center swipe DOWN rotates landscape→portrait', (tester) async {
    final c = await pumpGestures(tester);
    c
        .read(orientationProvider.notifier)
        .rotateTo(DeviceOrientationLock.landscape);
    final box = tester.getRect(find.byType(PlayerGestures));
    await tester.dragFrom(upperCenter(box), const Offset(0, 140));
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.read(orientationProvider), DeviceOrientationLock.portrait);
  });

  testWidgets('center swipe in the wrong direction does NOT rotate', (
    tester,
  ) async {
    final c = await pumpGestures(tester);
    final box = tester.getRect(find.byType(PlayerGestures));
    // Already portrait: a downward center swipe has nothing to open into.
    await tester.dragFrom(upperCenter(box), const Offset(0, 140));
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.read(orientationProvider), DeviceOrientationLock.portrait);
  });

  testWidgets('a swipe UP from below the middle still rotates', (tester) async {
    final c = await pumpGestures(tester);
    final box = tester.getRect(find.byType(PlayerGestures));
    // Only the strip at the very bottom is off limits — rotating must not
    // require reaching for the top half of the screen.
    await tester.dragFrom(
      Offset(box.center.dx, box.top + box.height * 0.70),
      const Offset(0, -140),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.read(orientationProvider), DeviceOrientationLock.landscape);
  });

  testWidgets(
    'a swipe UP from the bottom center does NOT rotate (system home gesture)',
    (tester) async {
      final c = await pumpGestures(tester);
      final box = tester.getRect(find.byType(PlayerGestures));
      // The reported accident: reaching for the system home gesture used to rotate.
      await tester.dragFrom(
        Offset(box.center.dx, box.bottom - 60),
        const Offset(0, -140),
      );
      await tester.pump(
        const Duration(seconds: 4),
      ); // drain any HUD/controls timers
      expect(c.read(orientationProvider), DeviceOrientationLock.portrait);
    },
  );

  testWidgets(
    'the top strip no longer rotates (pulling the status bar down is safe)',
    (tester) async {
      final c = await pumpGestures(tester);
      final box = tester.getRect(find.byType(PlayerGestures));
      // The reported accident: reaching for the system status bar used to rotate.
      await tester.dragFrom(
        Offset(box.center.dx, box.top + 6),
        const Offset(0, 140),
      );
      await tester.pump(
        const Duration(seconds: 4),
      ); // drain any HUD/controls timers
      expect(c.read(orientationProvider), DeviceOrientationLock.portrait);
    },
  );

  testWidgets('with the controls visible, the center swipe does NOT rotate', (
    tester,
  ) async {
    final c = await pumpGestures(tester);
    c.read(controlsVisibleProvider.notifier).show();
    await tester.pump();
    final box = tester.getRect(find.byType(PlayerGestures));
    await tester.dragFrom(box.center, const Offset(0, -140));
    await tester.pump(
      const Duration(seconds: 5),
    ); // drain controls auto-hide + HUD timers
    expect(c.read(orientationProvider), DeviceOrientationLock.portrait);
  });

  testWidgets('releasing a hold-to-speed restores the selected rate, not 1x', (
    tester,
  ) async {
    final c = await pumpGestures(tester);
    c.read(rateProvider.notifier).state = 1.5; // user's selected speed
    final box = tester.getRect(find.byType(PlayerGestures));
    // Long-press on the left half → hold-left accelerates; release restores.
    await tester.longPressAt(
      Offset(box.left + box.width * 0.25, box.center.dy),
    );
    await tester.pump(
      const Duration(milliseconds: 500),
    ); // drain gesture timers
    expect(c.read(rateProvider), 1.5);
  });
}
