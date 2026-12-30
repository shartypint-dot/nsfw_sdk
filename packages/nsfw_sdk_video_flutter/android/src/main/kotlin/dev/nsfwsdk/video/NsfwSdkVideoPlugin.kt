package dev.nsfwsdk.video

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

class NsfwSdkVideoPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var worker: ExecutorService
    private val main = Handler(Looper.getMainLooper())

    // Used on the worker thread only.
    private val open = HashMap<Int, MediaMetadataRetriever>()
    private var nextId = 1

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        worker = Executors.newSingleThreadExecutor()
        channel = MethodChannel(binding.binaryMessenger, "nsfw_sdk_video")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        worker.execute {
            open.values.forEach { it.release() }
            open.clear()
        }
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        worker.execute {
            try {
                val value: Any? = when (call.method) {
                    "open" -> openVideo(call.argument<String>("path")!!)
                    "frame" -> frame(
                        call.argument<Number>("id")!!.toInt(),
                        call.argument<Number>("timeMs")!!.toLong(),
                        call.argument<Number>("maxSide")!!.toInt(),
                    )
                    "close" -> {
                        open.remove(call.argument<Number>("id")!!.toInt())?.release()
                        null
                    }
                    else -> {
                        main.post { result.notImplemented() }
                        return@execute
                    }
                }
                main.post { result.success(value) }
            } catch (e: Throwable) {
                // No path or other user data in the message.
                main.post { result.error("video", e.javaClass.simpleName, null) }
            }
        }
    }

    private fun openVideo(path: String): Map<String, Any> {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(path)
            val duration = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)!!
                .toLong()
            val id = nextId++
            open[id] = retriever
            return mapOf("id" to id, "durationMs" to duration)
        } catch (e: Throwable) {
            retriever.release()
            throw e
        }
    }

    private fun frame(id: Int, timeMs: Long, maxSide: Int): Map<String, Any> {
        val retriever = open[id]!!
        val micros = timeMs * 1000
        val option = MediaMetadataRetriever.OPTION_CLOSEST
        val decoded: Bitmap? = if (Build.VERSION.SDK_INT >= 30) {
            val params = MediaMetadataRetriever.BitmapParams()
            params.preferredConfig = Bitmap.Config.ARGB_8888
            retriever.getScaledFrameAtTime(micros, option, maxSide, maxSide, params)
        } else {
            retriever.getFrameAtTime(micros, option)
        }
        var bitmap: Bitmap = decoded ?: throw IllegalStateException("no frame")

        val scale = maxSide.toFloat() / max(bitmap.width, bitmap.height)
        if (scale < 1f) {
            val scaled = Bitmap.createScaledBitmap(
                bitmap,
                max(1, (bitmap.width * scale).roundToInt()),
                max(1, (bitmap.height * scale).roundToInt()),
                true,
            )
            bitmap.recycle()
            bitmap = scaled
        }
        if (bitmap.config != Bitmap.Config.ARGB_8888) {
            val converted = bitmap.copy(Bitmap.Config.ARGB_8888, false)
            bitmap.recycle()
            bitmap = converted
        }

        // ARGB_8888 is stored as R, G, B, A bytes.
        val width = bitmap.width
        val height = bitmap.height
        val buffer = ByteBuffer.allocate(width * height * 4)
        bitmap.copyPixelsToBuffer(buffer)
        bitmap.recycle()
        return mapOf(
            "rgba" to buffer.array(),
            "width" to width,
            "height" to height,
            // Android does not report the time of the frame it returns.
            "timeMs" to timeMs,
        )
    }
}
