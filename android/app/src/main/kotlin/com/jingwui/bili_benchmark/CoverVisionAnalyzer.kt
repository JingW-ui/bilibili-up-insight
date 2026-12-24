package com.jingwui.bili_benchmark

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.Base64
import io.flutter.FlutterInjector
import java.nio.FloatBuffer
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * 离线封面视觉分析：u2netp 主体分割 + PP-OCRv6 small 文本检测/识别。
 *
 * 全部模型随 APK 内置，使用 ONNX Runtime Android 在本机推理，不访问网络。
 * 输出的掩码和文本框都会归一化到 0–1，供 Flutter 直接叠加绘制。
 */
internal object CoverVisionAnalyzer {
    private const val MODEL_NAME = "u2netp + PP-OCRv6 small"
    private const val DET_SIDE_LEN = 736
    private const val DET_THRESH = 0.3f
    private const val DET_BOX_THRESH = 0.5f
    private const val DET_UNCLIP_RATIO = 1.6f
    private const val REC_HEIGHT = 48
    private const val REC_MIN_WIDTH = 320
    private const val REC_MAX_WIDTH = 1600
    private const val REC_SCORE_THRESH = 0.5f
    private const val SEG_SIZE = 320
    private const val MASK_MAX_SIDE = 192

    private val env: OrtEnvironment by lazy { OrtEnvironment.getEnvironment() }
    private var detSession: OrtSession? = null
    private var recSession: OrtSession? = null
    private var segSession: OrtSession? = null
    private var detInput = "x"
    private var recInput = "x"
    private var segInput = "input.1"
    private var keys: List<String> = emptyList()
    private var loaded = false

    @Synchronized
    private fun ensureLoaded(context: Context) {
        if (loaded) return
        val start = System.currentTimeMillis()
        val options = OrtSession.SessionOptions().apply {
            setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
            setIntraOpNumThreads(
                Runtime.getRuntime().availableProcessors().coerceIn(1, 4)
            )
        }
        val det = env.createSession(
            loadAsset(context, "PP-OCRv6_det_small.onnx"),
            options,
        )
        val rec = env.createSession(
            loadAsset(context, "PP-OCRv6_rec_small.onnx"),
            options,
        )
        val seg = env.createSession(
            loadAsset(context, "u2netp.onnx"),
            options,
        )
        val rawKeys = loadAsset(context, "ppocr_v6_keys.txt")
            .toString(Charsets.UTF_8)
            .split("\n")
            .map { it.trimEnd('\r') }
        // index 0 是 CTC blank，末尾追加空格（与 RapidOCR CTCLabelDecode 一致）。
        val allKeys = ArrayList<String>(rawKeys.size + 2)
        allKeys.add("")
        allKeys.addAll(rawKeys)
        allKeys.add(" ")
        detInput = det.inputNames.first()
        recInput = rec.inputNames.first()
        segInput = seg.inputNames.first()
        detSession = det
        recSession = rec
        segSession = seg
        keys = allKeys
        loaded = true
        android.util.Log.i(
            "CoverVision",
            "models loaded in ${System.currentTimeMillis() - start}ms, classes=${allKeys.size}",
        )
    }

    private fun loadAsset(context: Context, name: String): ByteArray {
        val candidates = ArrayList<String>()
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            candidates.add(loader.getLookupKeyForAsset("assets/models/$name"))
        } catch (_: Throwable) {
        }
        candidates.add("flutter_assets/assets/models/$name")
        candidates.add("assets/models/$name")
        for (key in candidates) {
            try {
                context.assets.open(key).use { input ->
                    return input.readBytes()
                }
            } catch (_: Exception) {
            }
        }
        throw IllegalStateException("模型资源缺失：$name")
    }

    @Synchronized
    fun analyze(context: Context, bytes: ByteArray): Map<String, Any> {
        ensureLoaded(context)
        val options = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
            ?: throw IllegalStateException("封面图片解码失败")
        try {
            val seg = segment(bitmap)
            val ocr = recognize(bitmap)
            return mapOf(
                "modelName" to MODEL_NAME,
                "subjectRatio" to seg.ratio,
                "maskWidth" to seg.maskWidth,
                "maskHeight" to seg.maskHeight,
                "maskBits" to Base64.encodeToString(seg.bits, Base64.NO_WRAP),
                "maskLeft" to seg.rectLeft,
                "maskTop" to seg.rectTop,
                "maskRight" to seg.rectRight,
                "maskBottom" to seg.rectBottom,
                "textRatio" to ocr.textRatio,
                "textMaskWidth" to ocr.maskWidth,
                "textMaskHeight" to ocr.maskHeight,
                "textMaskBits" to Base64.encodeToString(ocr.maskBits, Base64.NO_WRAP),
                "textBoxes" to ocr.boxes,
                "textBlocks" to ocr.boxes.size,
                "textChars" to ocr.chars,
                "recognizedText" to ocr.text,
            )
        } finally {
            bitmap.recycle()
        }
    }

    @Synchronized
    fun close() {
        try {
            detSession?.close()
        } catch (_: Exception) {
        }
        try {
            recSession?.close()
        } catch (_: Exception) {
        }
        try {
            segSession?.close()
        } catch (_: Exception) {
        }
        detSession = null
        recSession = null
        segSession = null
        keys = emptyList()
        loaded = false
    }

    // ---------------------------------------------------------------------
    // u2netp 主体分割
    // ---------------------------------------------------------------------

    private class SegResult(
        val ratio: Double,
        val maskWidth: Int,
        val maskHeight: Int,
        val bits: ByteArray,
        val rectLeft: Double,
        val rectTop: Double,
        val rectRight: Double,
        val rectBottom: Double,
    )

    private fun segment(bitmap: Bitmap): SegResult {
        val session = segSession ?: throw IllegalStateException("分割模型未加载")
        val scaled = Bitmap.createScaledBitmap(bitmap, SEG_SIZE, SEG_SIZE, true)
        val pixels = IntArray(SEG_SIZE * SEG_SIZE)
        scaled.getPixels(pixels, 0, SEG_SIZE, 0, 0, SEG_SIZE, SEG_SIZE)
        if (scaled !== bitmap) scaled.recycle()

        val plane = SEG_SIZE * SEG_SIZE
        val input = FloatArray(3 * plane)
        val mean = floatArrayOf(0.485f, 0.456f, 0.406f)
        val std = floatArrayOf(0.229f, 0.224f, 0.225f)
        for (i in pixels.indices) {
            val p = pixels[i]
            input[i] = (((p shr 16) and 0xFF) / 255f - mean[0]) / std[0]
            input[plane + i] = (((p shr 8) and 0xFF) / 255f - mean[1]) / std[1]
            input[2 * plane + i] = ((p and 0xFF) / 255f - mean[2]) / std[2]
        }

        val raw = FloatArray(plane)
        val inputBuffer = FloatBuffer.allocate(input.size).apply {
            put(input)
            flip()
        }
        val tensor = OnnxTensor.createTensor(
            env,
            inputBuffer,
            longArrayOf(1, 3, SEG_SIZE.toLong(), SEG_SIZE.toLong()),
        )
        val result = session.run(mapOf(segInput to tensor))
        try {
            val out = result.get(0) as OnnxTensor
            val fb = out.floatBuffer
            fb.rewind()
            fb.get(raw, 0, min(raw.size, fb.remaining()))
        } finally {
            result.close()
            tensor.close()
        }

        var minV = Float.MAX_VALUE
        var maxV = -Float.MAX_VALUE
        for (v in raw) {
            if (v < minV) minV = v
            if (v > maxV) maxV = v
        }
        val span = maxV - minV
        if (span <= 0f) {
            return SegResult(
                0.0,
                0,
                0,
                ByteArray(0),
                0.0,
                0.0,
                0.0,
                0.0,
            )
        }
        var hit = 0
        for (i in raw.indices) {
            val v = (raw[i] - minV) / span
            raw[i] = v
            if (v > 0.5f) hit++
        }
        val ratio = hit.toDouble() / plane.toDouble()

        val maskWidth = MASK_MAX_SIDE
        val maskHeight = (MASK_MAX_SIDE.toDouble() * bitmap.height / bitmap.width)
            .roundToInt()
            .coerceIn(1, MASK_MAX_SIDE)
        val bits = ByteArray((maskWidth * maskHeight + 7) / 8)
        var minX = maskWidth
        var minY = maskHeight
        var maxX = -1
        var maxY = -1
        for (y in 0 until maskHeight) {
            val fy = ((y + 0.5f) / maskHeight * SEG_SIZE - 0.5f)
                .coerceIn(0f, (SEG_SIZE - 1).toFloat())
            val y0 = floor(fy).toInt()
            val y1 = min(SEG_SIZE - 1, y0 + 1)
            val ty = fy - y0
            for (x in 0 until maskWidth) {
                val fx = ((x + 0.5f) / maskWidth * SEG_SIZE - 0.5f)
                    .coerceIn(0f, (SEG_SIZE - 1).toFloat())
                val x0 = floor(fx).toInt()
                val x1 = min(SEG_SIZE - 1, x0 + 1)
                val tx = fx - x0
                val top = raw[y0 * SEG_SIZE + x0] * (1 - tx) + raw[y0 * SEG_SIZE + x1] * tx
                val bottom = raw[y1 * SEG_SIZE + x0] * (1 - tx) + raw[y1 * SEG_SIZE + x1] * tx
                val v = top * (1 - ty) + bottom * ty
                if (v > 0.5f) {
                    val idx = y * maskWidth + x
                    bits[idx shr 3] = (bits[idx shr 3].toInt() or (1 shl (idx and 7))).toByte()
                    if (x < minX) minX = x
                    if (x > maxX) maxX = x
                    if (y < minY) minY = y
                    if (y > maxY) maxY = y
                }
            }
        }
        val left = if (maxX >= minX) minX.toDouble() / maskWidth else 0.0
        val top = if (maxY >= minY) minY.toDouble() / maskHeight else 0.0
        val right = if (maxX >= minX) (maxX + 1).toDouble() / maskWidth else 0.0
        val bottom = if (maxY >= minY) (maxY + 1).toDouble() / maskHeight else 0.0
        return SegResult(ratio, maskWidth, maskHeight, bits, left, top, right, bottom)
    }

    // ---------------------------------------------------------------------
    // PP-OCRv6 文本检测 + 识别
    // ---------------------------------------------------------------------

    private class Box(
        var left: Float,
        var top: Float,
        var right: Float,
        var bottom: Float,
        var score: Float,
    )

    private class DetectResult(
        val boxes: List<Box>,
        val textRatio: Double,
        val maskWidth: Int,
        val maskHeight: Int,
        val maskBits: ByteArray,
    )

    private class OcrResult(
        val boxes: List<Map<String, Any>>,
        val chars: Int,
        val text: String,
        val textRatio: Double,
        val maskWidth: Int,
        val maskHeight: Int,
        val maskBits: ByteArray,
    )

    private fun recognize(bitmap: Bitmap): OcrResult {
        val detection = detect(bitmap)
        val candidates = detection.boxes
        val boxes = ArrayList<Map<String, Any>>()
        val lines = ArrayList<String>()
        var chars = 0
        val w = bitmap.width.toFloat()
        val h = bitmap.height.toFloat()
        for (box in candidates) {
            val item = recognizeOne(bitmap, box) ?: continue
            boxes.add(
                mapOf(
                    "left" to (box.left / w).coerceIn(0f, 1f).toDouble(),
                    "top" to (box.top / h).coerceIn(0f, 1f).toDouble(),
                    "right" to (box.right / w).coerceIn(0f, 1f).toDouble(),
                    "bottom" to (box.bottom / h).coerceIn(0f, 1f).toDouble(),
                    "score" to item.second.toDouble(),
                    "text" to item.first,
                )
            )
            lines.add(item.first)
            chars += item.first.count { !it.isWhitespace() }
        }
        return OcrResult(
            boxes = boxes,
            chars = chars,
            text = lines.joinToString("\n"),
            textRatio = detection.textRatio,
            maskWidth = detection.maskWidth,
            maskHeight = detection.maskHeight,
            maskBits = detection.maskBits,
        )
    }

    private fun detect(bitmap: Bitmap): DetectResult {
        val session = detSession ?: throw IllegalStateException("检测模型未加载")
        val srcW = bitmap.width
        val srcH = bitmap.height
        var ratio = if (min(srcW, srcH) < DET_SIDE_LEN) {
            DET_SIDE_LEN.toDouble() / min(srcW, srcH).toDouble()
        } else {
            1.0
        }
        // 与 RapidOCR 全局预处理一致：限制最大边，避免超大封面临时内存过高。
        if (max(srcW, srcH) * ratio > 2000.0) {
            ratio = 2000.0 / max(srcW, srcH).toDouble()
        }
        var rw = max(32, (srcW * ratio / 32.0).roundToInt() * 32)
        var rh = max(32, (srcH * ratio / 32.0).roundToInt() * 32)

        val scaled = Bitmap.createScaledBitmap(bitmap, rw, rh, true)
        val pixels = IntArray(rw * rh)
        scaled.getPixels(pixels, 0, rw, 0, 0, rw, rh)
        if (scaled !== bitmap) scaled.recycle()

        val plane = rw * rh
        val input = FloatArray(3 * plane)
        for (i in pixels.indices) {
            val p = pixels[i]
            input[i] = ((p shr 16) and 0xFF) / 127.5f - 1f
            input[plane + i] = ((p shr 8) and 0xFF) / 127.5f - 1f
            input[2 * plane + i] = (p and 0xFF) / 127.5f - 1f
        }
        val buffer = FloatBuffer.allocate(input.size).apply {
            put(input)
            flip()
        }
        val tensor = OnnxTensor.createTensor(
            env,
            buffer,
            longArrayOf(1, 3, rh.toLong(), rw.toLong()),
        )
        val result = session.run(mapOf(detInput to tensor))
        val prob = FloatArray(plane)
        try {
            val out = result.get(0) as OnnxTensor
            val fb = out.floatBuffer
            fb.rewind()
            fb.get(prob, 0, min(prob.size, fb.remaining()))
        } finally {
            result.close()
            tensor.close()
        }

        val mask = ByteArray(plane)
        for (i in 0 until plane) {
            if (prob[i] > DET_THRESH) mask[i] = 1
        }
        // 2×2 膨胀，把同一行相邻笔画连成一个候选框。
        val dilated = ByteArray(plane)
        for (y in 0 until rh) {
            val row = y * rw
            for (x in 0 until rw) {
                val i = row + x
                if (mask[i].toInt() != 0 ||
                    (x > 0 && mask[i - 1].toInt() != 0) ||
                    (y > 0 && mask[i - rw].toInt() != 0) ||
                    (x > 0 && y > 0 && mask[i - rw - 1].toInt() != 0)
                ) {
                    dilated[i] = 1
                }
            }
        }

        val queue = IntArray(plane)
        val boxes = ArrayList<Box>()
        for (start in 0 until plane) {
            if (dilated[start].toInt() == 0) continue
            var head = 0
            var tail = 1
            queue[0] = start
            dilated[start] = 0
            var minX = rw
            var minY = rh
            var maxX = -1
            var maxY = -1
            var count = 0
            var sumProb = 0f
            while (head < tail) {
                val idx = queue[head++]
                val x = idx % rw
                val y = idx / rw
                if (x < minX) minX = x
                if (x > maxX) maxX = x
                if (y < minY) minY = y
                if (y > maxY) maxY = y
                count++
                sumProb += prob[idx]
                val yStart = max(0, y - 1)
                val yEnd = min(rh - 1, y + 1)
                val xStart = max(0, x - 1)
                val xEnd = min(rw - 1, x + 1)
                for (ny in yStart..yEnd) {
                    val nrow = ny * rw
                    for (nx in xStart..xEnd) {
                        val ni = nrow + nx
                        if (dilated[ni].toInt() != 0) {
                            dilated[ni] = 0
                            queue[tail++] = ni
                        }
                    }
                }
            }
            val bw = maxX - minX + 1
            val bh = maxY - minY + 1
            if (bw < 3 || bh < 3 || bw * bh < 20) continue
            val score = if (count > 0) sumProb / count else 0f
            if (score < DET_BOX_THRESH) continue
            val dist = bw.toFloat() * bh.toFloat() * DET_UNCLIP_RATIO / (2f * (bw + bh))
            val left = max(0f, (minX - dist) / rw * srcW)
            val top = max(0f, (minY - dist) / rh * srcH)
            val right = min(srcW.toFloat(), (maxX + 1 + dist) / rw * srcW)
            val bottom = min(srcH.toFloat(), (maxY + 1 + dist) / rh * srcH)
            if (right - left <= 3f || bottom - top <= 3f) continue
            boxes.add(Box(left, top, right, bottom, score))
        }

        // 合并同一行被切开的文字片段，但不合并上下堆叠的两行标题。
        boxes.sortWith(compareBy<Box> { it.top }.thenBy { it.left })
        var changed = true
        while (changed) {
            changed = false
            val merged = ArrayList<Box>(boxes.size)
            for (b in boxes) {
                var done = false
                for (o in merged) {
                    val centerDiff = abs((b.top + b.bottom) - (o.top + o.bottom)) / 2f
                    val minH = min(b.bottom - b.top, o.bottom - o.top)
                    val maxH = max(b.bottom - b.top, o.bottom - o.top)
                    val gap = max(b.left, o.left) - min(b.right, o.right)
                    if (minH > 0f && centerDiff < 0.35f * minH && gap < 0.9f * maxH) {
                        o.left = min(o.left, b.left)
                        o.top = min(o.top, b.top)
                        o.right = max(o.right, b.right)
                        o.bottom = max(o.bottom, b.bottom)
                        o.score = max(o.score, b.score)
                        done = true
                        changed = true
                        break
                    }
                }
                if (!done) merged.add(Box(b.left, b.top, b.right, b.bottom, b.score))
            }
            boxes.clear()
            boxes.addAll(merged)
        }
        boxes.sortWith(
            compareBy<Box> { (it.top / 12f).roundToInt() }.thenBy { it.left }
        )

        // 文字占比按检测概率图的像素面积统计，而不是按 OCR 矩形框面积，
        // 避免「纽约」这种超大艺术字把周围背景也一起算成文字。
        var textHit = 0
        for (v in prob) {
            if (v > 0.5f) textHit++
        }
        val textRatio = textHit.toDouble() / plane.toDouble()
        val maskWidth = MASK_MAX_SIDE
        val maskHeight = (MASK_MAX_SIDE.toDouble() * bitmap.height / bitmap.width)
            .roundToInt()
            .coerceIn(1, MASK_MAX_SIDE)
        val bits = ByteArray((maskWidth * maskHeight + 7) / 8)
        for (y in 0 until maskHeight) {
            val fy = ((y + 0.5f) / maskHeight * rh - 0.5f)
                .coerceIn(0f, (rh - 1).toFloat())
            val y0 = floor(fy).toInt()
            val y1 = min(rh - 1, y0 + 1)
            val ty = fy - y0
            for (x in 0 until maskWidth) {
                val fx = ((x + 0.5f) / maskWidth * rw - 0.5f)
                    .coerceIn(0f, (rw - 1).toFloat())
                val x0 = floor(fx).toInt()
                val x1 = min(rw - 1, x0 + 1)
                val tx = fx - x0
                val top = prob[y0 * rw + x0] * (1 - tx) + prob[y0 * rw + x1] * tx
                val bottom = prob[y1 * rw + x0] * (1 - tx) + prob[y1 * rw + x1] * tx
                val v = top * (1 - ty) + bottom * ty
                if (v > 0.5f) {
                    val idx = y * maskWidth + x
                    bits[idx shr 3] = (bits[idx shr 3].toInt() or (1 shl (idx and 7))).toByte()
                }
            }
        }
        return DetectResult(
            boxes.take(30),
            textRatio,
            maskWidth,
            maskHeight,
            bits,
        )
    }

    private fun recognizeOne(bitmap: Bitmap, box: Box): Pair<String, Float>? {
        val session = recSession ?: throw IllegalStateException("识别模型未加载")
        val x1 = box.left.roundToInt().coerceIn(0, bitmap.width - 1)
        val y1 = box.top.roundToInt().coerceIn(0, bitmap.height - 1)
        val x2 = box.right.roundToInt().coerceIn(x1 + 1, bitmap.width)
        val y2 = box.bottom.roundToInt().coerceIn(y1 + 1, bitmap.height)
        val cropW = x2 - x1
        val cropH = y2 - y1
        if (cropW <= 2 || cropH <= 2) return null
        val crop = Bitmap.createBitmap(bitmap, x1, y1, cropW, cropH)
        try {
            val ratio = cropW.toFloat() / cropH.toFloat()
            val targetWidth = min(
                REC_MAX_WIDTH,
                max(REC_MIN_WIDTH, ceil(REC_HEIGHT * ratio.toDouble()).toInt()),
            )
            val resizedW = min(targetWidth, ceil(REC_HEIGHT * ratio.toDouble()).toInt())
                .coerceAtLeast(1)
            val resized = Bitmap.createScaledBitmap(crop, resizedW, REC_HEIGHT, true)
            val pixels = IntArray(resizedW * REC_HEIGHT)
            resized.getPixels(pixels, 0, resizedW, 0, 0, resizedW, REC_HEIGHT)
            if (resized !== crop) resized.recycle()

            val plane = REC_HEIGHT * targetWidth
            val input = FloatArray(3 * plane)
            for (y in 0 until REC_HEIGHT) {
                val srcRow = y * resizedW
                val dstRow = y * targetWidth
                for (x in 0 until resizedW) {
                    val p = pixels[srcRow + x]
                    input[dstRow + x] = ((p shr 16) and 0xFF) / 127.5f - 1f
                    input[plane + dstRow + x] = ((p shr 8) and 0xFF) / 127.5f - 1f
                    input[2 * plane + dstRow + x] = (p and 0xFF) / 127.5f - 1f
                }
            }
            val buffer = FloatBuffer.allocate(input.size).apply {
                put(input)
                flip()
            }
            val tensor = OnnxTensor.createTensor(
                env,
                buffer,
                longArrayOf(
                    1,
                    3,
                    REC_HEIGHT.toLong(),
                    targetWidth.toLong(),
                ),
            )
            val result = session.run(mapOf(recInput to tensor))
            try {
                val out = result.get(0) as OnnxTensor
                val fb = out.floatBuffer
                fb.rewind()
                val classes = keys.size
                if (classes <= 0) return null
                val steps = fb.limit() / classes
                val sb = StringBuilder()
                var confSum = 0f
                var confCount = 0
                var prev = 0
                for (t in 0 until steps) {
                    val base = t * classes
                    var bestIdx = 0
                    var bestProb = -Float.MAX_VALUE
                    for (c in 0 until classes) {
                        val v = fb.get(base + c)
                        if (v > bestProb) {
                            bestProb = v
                            bestIdx = c
                        }
                    }
                    if (bestIdx != 0 && bestIdx != prev) {
                        sb.append(keys[bestIdx])
                        confSum += bestProb
                        confCount++
                    }
                    prev = bestIdx
                }
                val text = sb.toString().trim()
                val score = if (confCount == 0) 0f else confSum / confCount
                if (text.isEmpty() || score < REC_SCORE_THRESH) return null
                return text to score
            } finally {
                result.close()
                tensor.close()
            }
        } finally {
            crop.recycle()
        }
    }
}