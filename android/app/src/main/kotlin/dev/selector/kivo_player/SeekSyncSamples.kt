package dev.selector.kivo_player

import android.content.Context
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

/** Looks up container sync samples without starting a second video decoder. */
internal object SeekSyncSamples {
    fun attach(context: Context, messenger: BinaryMessenger) {
        MethodChannel(
            messenger,
            "kivo/seek_sync_samples",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            if (call.method != "nearest") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val path = call.argument<String>("path")
            val targetUs = call.argument<Number>("targetUs")?.toLong()
            result.success(
                if (path.isNullOrEmpty() || targetUs == null || targetUs < 0) null
                else nearest(context, path, targetUs),
            )
        }
    }

    private fun nearest(context: Context, path: String, targetUs: Long): Long? {
        val uri = Uri.parse(path)
        if (uri.scheme !in listOf(null, "file", "content")) return null
        val extractor = MediaExtractor()
        return try {
            if (uri.scheme == "content" || uri.scheme == "file") {
                extractor.setDataSource(context, uri, null)
            } else {
                extractor.setDataSource(path)
            }
            val videoTracks = (0 until extractor.trackCount).filter { index ->
                extractor.getTrackFormat(index).getString(MediaFormat.KEY_MIME)
                    ?.startsWith("video/") == true
            }
            val track = videoTracks.singleOrNull() ?: return null
            extractor.selectTrack(track)
            extractor.seekTo(targetUs, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
            val time = extractor.sampleTime
            if (time < 0 || extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC == 0) null
            else time
        } catch (_: Exception) {
            // libmpv can play sources Android cannot index.
            null
        } finally {
            extractor.release()
        }
    }
}
