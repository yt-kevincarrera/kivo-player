import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef FindSeekSyncSample =
    Future<Duration?> Function(String path, Duration target);

final seekSyncSampleProvider = Provider<FindSeekSyncSample>((ref) {
  const channel = MethodChannel('kivo/seek_sync_samples');
  Future<int?>? pending;
  return (path, target) async {
    if (defaultTargetPlatform != TargetPlatform.android || pending != null) {
      return null;
    }
    final request = channel.invokeMethod<int>('nearest', {
      'path': path,
      'targetUs': target.inMicroseconds,
    });
    pending = request;
    try {
      final time = await request.timeout(const Duration(milliseconds: 80));
      return time == null ? null : Duration(microseconds: time);
    } on TimeoutException {
      return null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    } finally {
      // A timeout must not let repeat ticks pile up behind a slow USB read.
      unawaited(
        request.then<void>(
          (_) => pending = null,
          onError: (Object _, StackTrace __) => pending = null,
        ),
      );
    }
  };
});
