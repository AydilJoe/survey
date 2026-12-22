package com.aydiljoe.duitful

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors

/**
 * One slide of Kira's story as an mp4 (H.264 and AAC), made by the phone's own
 * encoder from the frames Flutter draws (lib/story/story_video.dart). It only
 * writes the file it is told to; nothing leaves the phone here.
 *
 * Channel `duitful/video`: `begin {path, width, height, fps, bitRate, sound,
 * soundRate}` (sound: 16-bit stereo, or null), `frame {rgba, stride, offset}`
 * in order, answered once it is taken, `finish`, `cancel` (removes the file).
 */
class DuitfulVideo(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "duitful/video")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    /** The video being made; [worker] only. */
    private var film: Film? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "begin" -> run(result) {
                    film?.drop()
                    film = null
                    film = Film(
                        File(call.argument<String>("path")!!),
                        call.argument<Int>("width")!!,
                        call.argument<Int>("height")!!,
                        call.argument<Int>("fps")!!,
                        call.argument<Int>("bitRate")!!,
                        call.argument<ByteArray>("sound"),
                        call.argument<Int>("soundRate")!!,
                    )
                }
                "frame" -> run(result) {
                    film!!.frame(
                        call.argument<ByteArray>("rgba")!!,
                        call.argument<Int>("stride")!!,
                        call.argument<Int>("offset")!!,
                    )
                }
                "finish" -> run(result) {
                    film!!.finish()
                    film = null
                }
                "cancel" -> run(result) {
                    film?.drop()
                    film = null
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun run(result: MethodChannel.Result, job: () -> Unit) {
        worker.execute {
            val done = runCatching(job)
            main.post {
                done.fold(
                    { result.success(null) },
                    { result.error("VIDEO", it.message ?: it.javaClass.simpleName, null) },
                )
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        worker.execute {
            film?.drop()
            film = null
        }
        worker.shutdown()
    }

    private class Sample(val data: ByteArray, val atUs: Long, val flags: Int)

    private class Film(
        private val file: File,
        private val width: Int,
        private val height: Int,
        private val fps: Int,
        bitRate: Int,
        sound: ByteArray?,
        soundRate: Int,
    ) {
        private var picture: MediaCodec? = null
        private var muxer: MediaMuxer? = null
        private var rolling = false
        private var videoTrack = -1
        private var soundTrack = -1
        private var soundFormat: MediaFormat? = null
        private val soundSamples = ArrayDeque<Sample>()
        private var frames = 0
        private val info = MediaCodec.BufferInfo()

        init {
            try {
                file.delete()
                if (sound != null) encodeSound(sound, soundRate)
                val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height).apply {
                    setInteger(
                        MediaFormat.KEY_COLOR_FORMAT,
                        MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible,
                    )
                    setInteger(MediaFormat.KEY_BIT_RATE, bitRate)
                    setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                    setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                    // What [toYuv] makes, so every player shows the same colours.
                    setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
                    setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
                    setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
                }
                val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
                picture = codec
                codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                codec.start()
                muxer = MediaMuxer(file.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            } catch (t: Throwable) {
                drop()
                throw t
            }
        }

        fun frame(rgba: ByteArray, stride: Int, offset: Int) {
            val codec = picture!!
            val at = freeInput(codec)
            // Asked first: asking again would take the image back.
            val size = codec.getInputBuffer(at)!!.capacity()
            toYuv(rgba, stride, offset, codec.getInputImage(at)!!)
            codec.queueInputBuffer(at, 0, size, timeOf(frames++), 0)
            drain(codec, false)
        }

        fun finish() {
            try {
                val codec = picture!!
                codec.queueInputBuffer(freeInput(codec), 0, 0, timeOf(frames), MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                drain(codec, true)
                writeSound(Long.MAX_VALUE)
                muxer!!.stop()
            } catch (t: Throwable) {
                drop()
                throw t
            }
            letGo()
        }

        /** Stops and removes what was written. */
        fun drop() {
            letGo()
            file.delete()
        }

        private fun letGo() {
            picture?.let { c ->
                runCatching { c.stop() }
                runCatching { c.release() }
            }
            picture = null
            runCatching { muxer?.release() }
            muxer = null
        }

        private fun timeOf(frame: Int) = frame * 1_000_000L / fps

        /** An empty input buffer, taking finished ones out while it waits. */
        private fun freeInput(codec: MediaCodec): Int {
            val until = System.nanoTime() + PATIENCE_NS
            while (true) {
                val at = codec.dequeueInputBuffer(5_000)
                if (at >= 0) return at
                drain(codec, false)
                check(System.nanoTime() < until) { "The video encoder stopped" }
            }
        }

        private fun drain(codec: MediaCodec, toTheEnd: Boolean) {
            val until = System.nanoTime() + PATIENCE_NS
            while (true) {
                val at = codec.dequeueOutputBuffer(info, if (toTheEnd) 5_000 else 0)
                when {
                    at == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val m = muxer!!
                        videoTrack = m.addTrack(codec.outputFormat)
                        soundFormat?.let { soundTrack = m.addTrack(it) }
                        m.start()
                        rolling = true
                    }
                    at >= 0 -> {
                        val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                        if (!config && info.size > 0) {
                            check(rolling) { "A frame before its format" }
                            writeSound(info.presentationTimeUs)
                            muxer!!.writeSampleData(videoTrack, codec.getOutputBuffer(at)!!, info)
                        }
                        codec.releaseOutputBuffer(at, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                    }
                    !toTheEnd -> return
                    else -> check(System.nanoTime() < until) { "The video encoder stopped" }
                }
            }
        }

        /** Sound goes in beside the picture it belongs to. */
        private fun writeSound(upToUs: Long) {
            if (soundTrack < 0) return
            val one = MediaCodec.BufferInfo()
            while (soundSamples.isNotEmpty() && soundSamples.first().atUs <= upToUs) {
                val s = soundSamples.removeFirst()
                one.set(0, s.data.size, s.atUs, s.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME)
                muxer!!.writeSampleData(soundTrack, ByteBuffer.wrap(s.data), one)
            }
        }

        /** The whole sound at once: a few seconds take a blink. */
        private fun encodeSound(pcm: ByteArray, rate: Int) {
            val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, rate, 2).apply {
                setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                setInteger(MediaFormat.KEY_BIT_RATE, 160_000)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16_384)
            }
            val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            try {
                codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                codec.start()
                val until = System.nanoTime() + PATIENCE_NS
                val got = MediaCodec.BufferInfo()
                var sent = 0
                var ended = false
                while (true) {
                    if (!ended) {
                        val at = codec.dequeueInputBuffer(2_000)
                        if (at >= 0) {
                            val buffer = codec.getInputBuffer(at)!!
                            // Whole stereo samples.
                            val n = minOf(buffer.remaining() / 4 * 4, pcm.size - sent)
                            buffer.put(pcm, sent, n)
                            val time = sent / 4 * 1_000_000L / rate
                            sent += n
                            ended = sent >= pcm.size
                            codec.queueInputBuffer(
                                at, 0, n, time,
                                if (ended) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0,
                            )
                        }
                    }
                    val at = codec.dequeueOutputBuffer(got, 2_000)
                    if (at == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        soundFormat = codec.outputFormat
                    } else if (at >= 0) {
                        if (got.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0 && got.size > 0) {
                            val data = ByteArray(got.size)
                            codec.getOutputBuffer(at)!!.apply {
                                position(got.offset)
                                get(data)
                            }
                            soundSamples.add(Sample(data, got.presentationTimeUs, got.flags))
                        }
                        codec.releaseOutputBuffer(at, false)
                        if (got.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                    }
                    check(System.nanoTime() < until) { "The sound encoder stopped" }
                }
            } finally {
                runCatching { codec.stop() }
                codec.release()
            }
        }

        private val row = ByteArray(width)

        /** Flutter's RGBA into the encoder's own layout, BT.709. */
        private fun toYuv(rgba: ByteArray, stride: Int, offset: Int, image: android.media.Image) {
            val (py, pu, pv) = image.planes
            val yb = py.buffer
            for (y in 0 until height) {
                var i = offset + y * stride
                for (x in 0 until width) {
                    val r = rgba[i].toInt() and 0xff
                    val g = rgba[i + 1].toInt() and 0xff
                    val b = rgba[i + 2].toInt() and 0xff
                    row[x] = ((11966 * r + 40254 * g + 4064 * b + ROUND_Y) shr 16).toByte()
                    i += 4
                }
                yb.position(y * py.rowStride)
                yb.put(row)
            }
            val ub = pu.buffer
            val vb = pv.buffer
            for (y in 0 until height / 2) {
                var i = offset + y * 2 * stride
                var u = y * pu.rowStride
                var v = y * pv.rowStride
                for (x in 0 until width / 2) {
                    val j = i + stride
                    val r = (rgba[i].toInt() and 0xff) + (rgba[i + 4].toInt() and 0xff) +
                        (rgba[j].toInt() and 0xff) + (rgba[j + 4].toInt() and 0xff)
                    val g = (rgba[i + 1].toInt() and 0xff) + (rgba[i + 5].toInt() and 0xff) +
                        (rgba[j + 1].toInt() and 0xff) + (rgba[j + 5].toInt() and 0xff)
                    val b = (rgba[i + 2].toInt() and 0xff) + (rgba[i + 6].toInt() and 0xff) +
                        (rgba[j + 2].toInt() and 0xff) + (rgba[j + 6].toInt() and 0xff)
                    ub.put(u, ((-6596 * r - 22189 * g + 28785 * b + ROUND_C) shr 18).toByte())
                    vb.put(v, ((28785 * r - 26145 * g - 2640 * b + ROUND_C) shr 18).toByte())
                    u += pu.pixelStride
                    v += pv.pixelStride
                    i += 8
                }
            }
        }
    }

    private companion object {
        const val PATIENCE_NS = 8_000_000_000L
        const val ROUND_Y = (16 shl 16) + (1 shl 15)
        const val ROUND_C = (128 shl 18) + (1 shl 17)
    }
}
