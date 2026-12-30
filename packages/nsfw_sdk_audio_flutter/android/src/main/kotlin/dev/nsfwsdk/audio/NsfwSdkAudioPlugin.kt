package dev.nsfwsdk.audio

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.OutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors

private const val RATE = 16000

/**
 * Decodes the sound of a file to 16 kHz mono 16 bit samples in a temporary
 * file, and reads ranges of it.
 */
class NsfwSdkAudioPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var context: Context? = null
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val open = HashMap<Int, File>()
    private var nextId = 1

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "nsfw_sdk_audio")
        channel?.setMethodCallHandler(this)
        // Decoded sound left behind by an app that was killed.
        val old = System.currentTimeMillis() - 24 * 60 * 60 * 1000
        worker.execute {
            context?.cacheDir?.listFiles()?.forEach {
                if (it.name.startsWith("nsfw_audio") && it.lastModified() < old) it.delete()
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        worker.execute {
            open.values.forEach { it.delete() }
            open.clear()
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        worker.execute {
            try {
                val value: Any? = when (call.method) {
                    "open" -> openAudio(call.argument<String>("path")!!)
                    "read" -> read(
                        call.argument<Int>("id")!!,
                        call.argument<Number>("from")!!.toLong(),
                        call.argument<Int>("count")!!,
                    )
                    "close" -> {
                        open.remove(call.argument<Int>("id")!!)?.delete()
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
                main.post { result.error("audio", "could not read the audio", null) }
            }
        }
    }

    private fun openAudio(path: String): Map<String, Any> {
        if (!hasSound(path)) return mapOf("noSound" to true)
        val file = File.createTempFile("nsfw_audio", ".pcm", context!!.cacheDir)
        try {
            val samples = file.outputStream().buffered().use { decode(path, it) }
            val id = nextId++
            open[id] = file
            return mapOf("id" to id, "samples" to samples)
        } catch (e: Throwable) {
            file.delete()
            throw e
        }
    }

    private fun hasSound(path: String): Boolean {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(path)
            return (0 until extractor.trackCount).any {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)
                    ?.startsWith("audio/") == true
            }
        } finally {
            extractor.release()
        }
    }

    private fun read(id: Int, from: Long, count: Int): ByteArray {
        require(count in 0..RATE * 60)
        RandomAccessFile(open.getValue(id), "r").use {
            val start = (from * 2).coerceIn(0, it.length())
            val size = minOf(count * 2L, it.length() - start).toInt()
            val bytes = ByteArray(size)
            it.seek(start)
            it.readFully(bytes)
            return bytes
        }
    }

    /** Returns the number of samples written. */
    private fun decode(path: String, out: OutputStream): Long {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            val track = (0 until extractor.trackCount).first {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)!!
                    .startsWith("audio/")
            }
            val format = extractor.getTrackFormat(track)
            extractor.selectTrack(track)
            val decoder =
                MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec = decoder
            decoder.configure(format, null, null, 0)
            decoder.start()

            var resampler: Resampler? = null
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var isFloat = false
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var idle = 0
            while (true) {
                if (!inputDone) {
                    val index = decoder.dequeueInputBuffer(10_000)
                    if (index >= 0) {
                        val size =
                            extractor.readSampleData(decoder.getInputBuffer(index)!!, 0)
                        if (size < 0) {
                            decoder.queueInputBuffer(
                                index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                            )
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(
                                index, 0, size, extractor.sampleTime, 0,
                            )
                            extractor.advance()
                        }
                    }
                }
                val index = decoder.dequeueOutputBuffer(info, 10_000)
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val output = decoder.outputFormat
                    channels = output.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    rate = output.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    isFloat = output.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                        output.getInteger(MediaFormat.KEY_PCM_ENCODING) ==
                        AudioFormat.ENCODING_PCM_FLOAT
                } else if (index >= 0) {
                    idle = 0
                    val buffer = decoder.getOutputBuffer(index)!!
                    buffer.position(info.offset)
                    buffer.limit(info.offset + info.size)
                    val target = resampler ?: Resampler(rate, out).also { resampler = it }
                    mix(buffer.order(ByteOrder.nativeOrder()), channels, isFloat, target)
                    decoder.releaseOutputBuffer(index, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                } else if (inputDone && ++idle > 500) {
                    error("the decoder stopped answering")
                }
            }
            return resampler?.written ?: 0
        } finally {
            codec?.release()
            extractor.release()
        }
    }

    private fun mix(buffer: ByteBuffer, channels: Int, isFloat: Boolean, out: Resampler) {
        val width = if (isFloat) 4 else 2
        while (buffer.remaining() >= width * channels) {
            var sum = 0f
            repeat(channels) {
                sum += if (isFloat) buffer.float else buffer.short / 32768f
            }
            out.add(sum / channels)
        }
    }
}

/**
 * Changes the sample rate to 16 kHz by averaging the input that falls on each
 * output sample. Simple, and good enough for speech recognition.
 */
private class Resampler(private val from: Int, private val out: OutputStream) {
    var written = 0L
        private set
    private var sum = 0f
    private var count = 0
    private var phase = 0L

    fun add(sample: Float) {
        sum += sample
        count++
        phase += RATE
        if (phase < from) return
        val value = (sum / count * 32767f).toInt().coerceIn(-32768, 32767)
        // More than once when the input rate is below 16 kHz.
        while (phase >= from) {
            phase -= from
            out.write(value and 0xff)
            out.write(value shr 8 and 0xff)
            written++
        }
        sum = 0f
        count = 0
    }
}
