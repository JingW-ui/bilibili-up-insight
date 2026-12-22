package com.jingwui.bili_benchmark

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Process
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.nio.ShortBuffer
import kotlin.math.floor
import kotlin.math.roundToInt

/**
 * 基于系统 MediaExtractor + MediaCodec 的快速音频解码器。
 *
 * 优化点（相对早期逐块分配 FloatArray/ByteBuffer 的实现）：
 * - 解码线程使用音频优先级，输入/输出缓冲循环改为非阻塞排空，减少 10ms 空等；
 * - 重采样直接消费 ShortBuffer/FloatBuffer，按输出点即时混音，避免每块生成
 *   多份中间数组；输出字节写入 16KB 复用缓冲后批量落盘；
 * - 跨输出缓冲区保持插值状态，消除块边界掉帧。
 */
internal object AudioPcmDecoder {
    fun decode(inputPath: String, outputPath: String, targetRate: Int): Long {
        try {
            Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
        } catch (_: Exception) {
        }
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        var output: BufferedOutputStream? = null
        val outFile = File(outputPath)
        var completed = false
        try {
            extractor.setDataSource(inputPath)
            var trackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    trackIndex = i
                    format = f
                    break
                }
            }
            if (trackIndex < 0 || format == null) {
                throw IllegalStateException("音频文件中没有可解码的音轨")
            }
            extractor.selectTrack(trackIndex)
            val mime = format.getString(MediaFormat.KEY_MIME)
                ?: throw IllegalStateException("未知音频编码")
            decoder = MediaCodec.createDecoderByType(mime)
            decoder.configure(format, null, null, 0)
            decoder.start()
            output = BufferedOutputStream(FileOutputStream(outFile), 256 * 1024)

            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var resampler: StreamingResampler? = null
            var pcmFloat = false
            var sampleCount = 0L

            while (!outputDone) {
                var didWork = false
                if (!inputDone) {
                    val inIndex = decoder.dequeueInputBuffer(0)
                    if (inIndex >= 0) {
                        val inputBuffer = decoder.getInputBuffer(inIndex)
                            ?: throw IllegalStateException("无法获取音频解码输入缓冲")
                        val sampleSize = extractor.readSampleData(inputBuffer, 0)
                        if (sampleSize < 0) {
                            decoder.queueInputBuffer(
                                inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(
                                inIndex, 0, sampleSize, extractor.sampleTime, 0
                            )
                            extractor.advance()
                        }
                        didWork = true
                    }
                }

                while (true) {
                    val outIndex = decoder.dequeueOutputBuffer(info, 0)
                    if (outIndex == MediaCodec.INFO_TRY_AGAIN_LATER) break
                    didWork = true
                    when {
                        outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            val outFormat = decoder.outputFormat
                            val srcRate = outFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                            val channels = outFormat
                                .getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                                .coerceAtLeast(1)
                            pcmFloat = outFormat.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                                outFormat.getInteger(MediaFormat.KEY_PCM_ENCODING) ==
                                AudioFormat.ENCODING_PCM_FLOAT
                            resampler = StreamingResampler(srcRate, targetRate, channels)
                        }
                        outIndex >= 0 -> {
                            if (info.size > 0) {
                                val raw = decoder.getOutputBuffer(outIndex)
                                if (raw != null) {
                                    val r = resampler
                                        ?: throw IllegalStateException("音频解码器未提供输出格式")
                                    val slice = raw.duplicate()
                                    slice.position(info.offset)
                                    slice.limit(info.offset + info.size)
                                    slice.order(ByteOrder.LITTLE_ENDIAN)
                                    sampleCount += if (pcmFloat) {
                                        r.processFloat(slice.asFloatBuffer(), output)
                                    } else {
                                        r.processShort(slice.asShortBuffer(), output)
                                    }
                                }
                            }
                            decoder.releaseOutputBuffer(outIndex, false)
                            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                                outputDone = true
                            }
                        }
                    }
                    if (outputDone) break
                }

                if (!outputDone && !didWork) {
                    // 编解码器暂时没有可交换的缓冲，让出 1ms，避免空转占满 CPU。
                    try {
                        Thread.sleep(1)
                    } catch (_: InterruptedException) {
                        Thread.currentThread().interrupt()
                    }
                }
            }

            val r = resampler ?: throw IllegalStateException("音频解码器未产生输出")
            sampleCount += r.flush(output)
            output.flush()
            if (sampleCount <= 0L) {
                throw IllegalStateException("音频解码后没有采样数据")
            }
            completed = true
            return sampleCount
        } finally {
            try {
                output?.close()
            } catch (_: Exception) {
            }
            if (!completed) {
                try {
                    outFile.delete()
                } catch (_: Exception) {
                }
            }
            try {
                decoder?.stop()
            } catch (_: Exception) {
            }
            try {
                decoder?.release()
            } catch (_: Exception) {
            }
            try {
                extractor.release()
            } catch (_: Exception) {
            }
        }
    }

    /** 流式多声道混音 + 线性重采样，输出 16-bit 小端单声道 PCM。 */
    private class StreamingResampler(
        srcRate: Int,
        dstRate: Int,
        private val channels: Int,
    ) {
        private val step = srcRate.toDouble() / dstRate.toDouble()
        private var nextOutPos = 0.0
        private var baseFrame = 0L
        private var prevMono = 0f
        private var hasPrev = false
        private var mono = FloatArray(4096)
        private val outBytes = ByteArray(16 * 1024)
        private var outCount = 0

        private fun ensureMono(size: Int) {
            if (mono.size < size) {
                mono = FloatArray(maxOf(size, mono.size * 2))
            }
        }

        fun processShort(sb: ShortBuffer, out: BufferedOutputStream): Long {
            val frames = sb.remaining() / channels
            if (frames <= 0) return 0L
            ensureMono(frames)
            val scale = 1f / (32768f * channels)
            var cursor = 0
            for (i in 0 until frames) {
                var sum = 0
                for (c in 0 until channels) sum += sb.get(cursor++)
                mono[i] = sum * scale
            }
            return emit(out, frames)
        }

        fun processFloat(fb: FloatBuffer, out: BufferedOutputStream): Long {
            val frames = fb.remaining() / channels
            if (frames <= 0) return 0L
            ensureMono(frames)
            val invChannels = 1f / channels
            var cursor = 0
            for (i in 0 until frames) {
                var sum = 0f
                for (c in 0 until channels) sum += fb.get(cursor++)
                mono[i] = sum * invChannels
            }
            return emit(out, frames)
        }

        private fun emit(out: BufferedOutputStream, frames: Int): Long {
            var emitted = 0L
            while (true) {
                val pos = nextOutPos
                val i = floor(pos).toLong()
                val rel0 = i - baseFrame
                val rel1 = rel0 + 1L
                if (rel0 < -1L || rel1 >= frames) break
                val s0 = if (rel0 == -1L) prevMono else mono[rel0.toInt()]
                val s1 = mono[rel1.toInt()]
                val frac = (pos - i).toFloat()
                val v = (s0 + (s1 - s0) * frac).coerceIn(-1f, 1f)
                append(out, (v * 32767f).roundToInt().coerceIn(-32768, 32767))
                emitted++
                nextOutPos += step
            }
            prevMono = mono[frames - 1]
            hasPrev = true
            baseFrame += frames
            return emitted
        }

        /** 冲刷末尾不足一帧的插值样本（保持最后一个采样值）。 */
        fun flush(out: BufferedOutputStream): Long {
            var emitted = 0L
            if (hasPrev) {
                while (true) {
                    val i = floor(nextOutPos).toLong()
                    if (i > baseFrame - 1L) break
                    if (i < baseFrame - 1L) break
                    append(out, (prevMono.coerceIn(-1f, 1f) * 32767f).roundToInt()
                        .coerceIn(-32768, 32767))
                    emitted++
                    nextOutPos += step
                }
            }
            if (outCount > 0) {
                out.write(outBytes, 0, outCount)
                outCount = 0
            }
            return emitted
        }

        private fun append(out: BufferedOutputStream, sample: Int) {
            if (outCount + 2 > outBytes.size) {
                out.write(outBytes, 0, outCount)
                outCount = 0
            }
            outBytes[outCount++] = (sample and 0xFF).toByte()
            outBytes[outCount++] = ((sample shr 8) and 0xFF).toByte()
        }
    }
}