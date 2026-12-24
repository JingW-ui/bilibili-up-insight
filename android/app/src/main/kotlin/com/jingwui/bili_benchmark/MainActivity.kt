package com.jingwui.bili_benchmark

import android.app.ActivityManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.webkit.CookieManager
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.floor
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    private val channelName = "com.jingwui.bili_benchmark/files"
    private val audioPlayerChannelName = "com.jingwui.bili_benchmark/audio_player"
    private val coverVisionChannelName = "com.jingwui.bili_benchmark/cover_vision"
    private var audioPlayer: MediaPlayer? = null
    private var audioPlayerSpeed = 1.0f
    private var audioCompleted = false

    // 复用 Application 中创建的缓存引擎：划掉最近任务后引擎和 Dart 转写任务仍由前台服务保活。
    override fun getCachedEngineId(): String = BenchmarkApp.MAIN_ENGINE_ID

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToDownloads" -> {
                        val fileName = sanitizeFileName(call.argument<String>("fileName").orEmpty())
                        val content = call.argument<String>("content").orEmpty()
                        val mimeType = call.argument<String>("mimeType") ?: "text/plain"
                        try {
                            result.success(saveToDownloads(fileName, content, mimeType))
                        } catch (e: Exception) {
                            result.error("SAVE_FAILED", e.message ?: "保存失败", null)
                        }
                    }
                    "saveFileToDownloads" -> {
                        val fileName = sanitizeFileName(call.argument<String>("fileName").orEmpty(), "音频.m4a")
                        val sourcePath = call.argument<String>("sourcePath").orEmpty()
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        if (sourcePath.isEmpty() || !File(sourcePath).isFile) {
                            result.error("SAVE_FAILED", "找不到待保存的音频文件", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(saveFileToDownloads(fileName, sourcePath, mimeType))
                        } catch (e: Exception) {
                            result.error("SAVE_FAILED", e.message ?: "保存失败", null)
                        }
                    }
                    "decodeAudioToPcm" -> {
                        val inputPath = call.argument<String>("inputPath").orEmpty()
                        val outputPath = call.argument<String>("outputPath").orEmpty()
                        val sampleRate = call.argument<Int>("sampleRate") ?: 16000
                        if (inputPath.isEmpty() || !File(inputPath).isFile) {
                            result.error("DECODE_FAILED", "找不到音频文件", null)
                            return@setMethodCallHandler
                        }
                        if (outputPath.isEmpty()) {
                            result.error("DECODE_FAILED", "输出路径为空", null)
                            return@setMethodCallHandler
                        }
                        // 解码放到后台线程并提升线程优先级，避免卡住界面或解码饿死。
                        Thread {
                            try {
                                val count = AudioPcmDecoder.decode(inputPath, outputPath, sampleRate)
                                runOnUiThread { result.success(count) }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.error("DECODE_FAILED", e.message ?: "音频解码失败", null)
                                }
                            }
                        }.apply {
                            name = "AsrAudioDecode"
                            start()
                        }
                    }
                    "getAsrProfile" -> {
                        result.success(asrDeviceProfile())
                    }
                    "systemAsrAvailable" -> {
                        result.success(isSystemAsrAvailable())
                    }
                    "asrDiagnostics" -> {
                        result.success(systemAsrDiagnostics())
                    }
                    "getBiliWebCookies" -> {
                        result.success(readBiliWebCookies())
                    }
                    "clearBiliWebCookies" -> {
                        CookieManager.getInstance().removeAllCookies {
                            CookieManager.getInstance().flush()
                            result.success(true)
                        }
                    }
                    "systemAsrSegment" -> {
                        val pcmPath = call.argument<String>("pcmPath").orEmpty()
                        val startSample = call.argument<Number>("startSample")?.toLong() ?: 0L
                        val endSample = call.argument<Number>("endSample")?.toLong() ?: 0L
                        val language = call.argument<String>("language")
                            ?.takeIf { it.isNotBlank() } ?: "zh-CN"
                        systemAsrSegment(pcmPath, startSample, endSample, language, result)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, audioPlayerChannelName)
            .setMethodCallHandler { call, result -> handleAudioPlayerCall(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, coverVisionChannelName)
            .setMethodCallHandler { call, result -> handleCoverVisionCall(call, result) }
    }

    private fun handleCoverVisionCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "analyze" -> {
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null || bytes.isEmpty()) {
                    result.error("COVER_ANALYZE_FAILED", "封面图片为空", null)
                    return
                }
                val mainHandler = Handler(Looper.getMainLooper())
                Thread {
                    try {
                        val data = CoverVisionAnalyzer.analyze(applicationContext, bytes)
                        mainHandler.post { result.success(data) }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error(
                                "COVER_ANALYZE_FAILED",
                                e.message ?: "封面离线分析失败",
                                null,
                            )
                        }
                    }
                }.apply {
                    name = "CoverVisionAnalyze"
                    start()
                }
            }
            "dispose" -> {
                val mainHandler = Handler(Looper.getMainLooper())
                Thread {
                    CoverVisionAnalyzer.close()
                    mainHandler.post { result.success(true) }
                }.start()
            }
            else -> result.notImplemented()
        }
    }

    override fun onDestroy() {
        releaseAudioPlayer()
        super.onDestroy()
    }

    private fun handleAudioPlayerCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "load" -> {
                val path = call.argument<String>("path").orEmpty()
                if (path.isEmpty() || !File(path).isFile) {
                    result.error("AUDIO_LOAD_FAILED", "找不到音频文件", null)
                    return
                }
                try {
                    releaseAudioPlayer()
                    val player = MediaPlayer().apply {
                        setAudioAttributes(
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_MEDIA)
                                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                                .build()
                        )
                        setDataSource(path)
                        prepare()
                        setOnCompletionListener { audioCompleted = true }
                    }
                    audioPlayer = player
                    audioPlayerSpeed = 1.0f
                    audioCompleted = false
                    result.success(audioPlayerState())
                } catch (e: Exception) {
                    releaseAudioPlayer()
                    result.error("AUDIO_LOAD_FAILED", e.message ?: "音频加载失败", null)
                }
            }
            "play" -> {
                val player = audioPlayer
                if (player == null) {
                    result.error("AUDIO_NOT_LOADED", "音频尚未加载", null)
                    return
                }
                try {
                    if (audioCompleted) {
                        player.seekTo(0)
                        audioCompleted = false
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        player.playbackParams = player.playbackParams
                            .setSpeed(audioPlayerSpeed)
                            .setPitch(1.0f)
                    }
                    player.start()
                    result.success(audioPlayerState())
                } catch (e: Exception) {
                    result.error("AUDIO_PLAY_FAILED", e.message ?: "播放失败", null)
                }
            }
            "pause" -> {
                val player = audioPlayer
                if (player != null && player.isPlaying) {
                    try {
                        player.pause()
                    } catch (_: Exception) {
                    }
                }
                result.success(audioPlayerState())
            }
            "seek" -> {
                val player = audioPlayer
                if (player == null) {
                    result.error("AUDIO_NOT_LOADED", "音频尚未加载", null)
                    return
                }
                val target = call.argument<Number>("positionMs")?.toLong() ?: 0L
                try {
                    player.seekTo(target.coerceIn(0L, player.duration.toLong().coerceAtLeast(0L)).toInt())
                    audioCompleted = false
                    result.success(audioPlayerState())
                } catch (e: Exception) {
                    result.error("AUDIO_SEEK_FAILED", e.message ?: "跳转失败", null)
                }
            }
            "setSpeed" -> {
                val speed = (call.argument<Number>("speed")?.toFloat() ?: 1.0f)
                    .coerceIn(0.5f, 2.0f)
                audioPlayerSpeed = speed
                val player = audioPlayer
                if (player != null && player.isPlaying && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    try {
                        player.playbackParams = player.playbackParams
                            .setSpeed(audioPlayerSpeed)
                            .setPitch(1.0f)
                    } catch (_: Exception) {
                    }
                }
                result.success(audioPlayerState())
            }
            "state" -> result.success(audioPlayerState())
            "stop" -> {
                releaseAudioPlayer()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun audioPlayerState(): Map<String, Any> {
        val player = audioPlayer
        val playing = try {
            player?.isPlaying == true
        } catch (_: Exception) {
            false
        }
        val position = try {
            player?.currentPosition?.toLong() ?: 0L
        } catch (_: Exception) {
            0L
        }
        val duration = try {
            player?.duration?.toLong()?.coerceAtLeast(0L) ?: 0L
        } catch (_: Exception) {
            0L
        }
        return mapOf(
            "loaded" to (player != null),
            "positionMs" to position,
            "durationMs" to duration,
            "playing" to playing,
            "completed" to audioCompleted,
            "speed" to audioPlayerSpeed.toDouble()
        )
    }

    private fun releaseAudioPlayer() {
        val player = audioPlayer
        audioPlayer = null
        audioCompleted = false
        if (player != null) {
            try {
                if (player.isPlaying) player.stop()
            } catch (_: Exception) {
            }
            try {
                player.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun sanitizeFileName(name: String, fallback: String = "字幕.txt"): String {
        val cleaned = name.replace(Regex("[\\\\/:*?\"<>|\\r\\n]"), "_").trim()
        return cleaned.ifEmpty { fallback }
    }

    private fun saveToDownloads(fileName: String, content: String, mimeType: String): String {
        val bytes = content.toByteArray(Charsets.UTF_8)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/UP主解析")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("无法创建下载文件")
            try {
                resolver.openOutputStream(uri)?.use { it.write(bytes) }
                    ?: throw IllegalStateException("无法写入下载文件")
                val done = ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }
                resolver.update(uri, done, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            return "下载/UP主解析/$fileName"
        }

        // Android 9 及以下：能写公共下载目录就直接写，否则退到应用专属目录（无需存储权限）。
        val publicDir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "UP主解析")
        val privateDir = File(getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: filesDir, "UP主解析")
        val usePublic = (publicDir.exists() || publicDir.mkdirs()) && publicDir.canWrite()
        val targetDir = if (usePublic) publicDir else privateDir
        if (!targetDir.exists()) targetDir.mkdirs()
        val file = uniqueFile(targetDir, fileName)
        file.writeBytes(bytes)
        return if (usePublic) "下载/UP主解析/${file.name}" else file.absolutePath
    }

    private fun saveFileToDownloads(fileName: String, sourcePath: String, mimeType: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/UP主解析")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("无法创建下载文件")
            try {
                File(sourcePath).inputStream().use { input ->
                    resolver.openOutputStream(uri)?.use { output -> input.copyTo(output) }
                        ?: throw IllegalStateException("无法写入下载文件")
                }
                val done = ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }
                resolver.update(uri, done, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            return "下载/UP主解析/$fileName"
        }

        // Android 9 及以下：能写公共下载目录就直接写，否则退到应用专属目录（无需存储权限）。
        val publicDir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "UP主解析")
        val privateDir = File(getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: filesDir, "UP主解析")
        val usePublic = (publicDir.exists() || publicDir.mkdirs()) && publicDir.canWrite()
        val targetDir = if (usePublic) publicDir else privateDir
        if (!targetDir.exists()) targetDir.mkdirs()
        val file = uniqueFile(targetDir, fileName)
        File(sourcePath).inputStream().use { input ->
            file.outputStream().use { output -> input.copyTo(output) }
        }
        return if (usePublic) "下载/UP主解析/${file.name}" else file.absolutePath
    }

    /** 读取应用内 WebView 完成 B 站官方登录后的 Cookie（含 HttpOnly 的 SESSDATA）。 */
    private fun readBiliWebCookies(): Map<String, String> {
        val cookieManager = CookieManager.getInstance()
        cookieManager.setAcceptCookie(true)
        val values = LinkedHashMap<String, String>()
        for (url in listOf(
            "https://www.bilibili.com/",
            "https://passport.bilibili.com/",
            "https://m.bilibili.com/"
        )) {
            val raw = cookieManager.getCookie(url) ?: continue
            for (chunk in raw.split(';')) {
                val index = chunk.indexOf('=')
                if (index <= 0) continue
                val key = chunk.substring(0, index).trim()
                if (key.isEmpty() || values.containsKey(key)) continue
                val value = chunk.substring(index + 1).trim().trim('"')
                if (value.isNotEmpty()) values[key] = value
            }
        }
        return mapOf(
            "sessdata" to (values["SESSDATA"] ?: ""),
            "dede" to (values["DedeUserID"] ?: ""),
            "biliJct" to (values["bili_jct"] ?: ""),
        )
    }

    /** Android 13+ 是否存在可用的系统语音识别服务（离线或在线）。 */
    private fun isSystemAsrAvailable(): Boolean {
        return systemAsrDiagnostics()["available"] as? Boolean ?: false
    }

    /** 供设置页展示的系统 ASR 诊断信息：Android 版本、离线/系统服务可用性。 */
    private fun systemAsrDiagnostics(): Map<String, Any> {
        val sdk = Build.VERSION.SDK_INT
        val android13Plus = sdk >= Build.VERSION_CODES.TIRAMISU
        var onDevice = false
        var service = false
        if (android13Plus) {
            try {
                onDevice = SpeechRecognizer.isOnDeviceRecognitionAvailable(applicationContext)
            } catch (_: Exception) {
                onDevice = false
            }
            try {
                service = SpeechRecognizer.isRecognitionAvailable(applicationContext)
            } catch (_: Exception) {
                service = false
            }
        }
        return mapOf(
            "sdkInt" to sdk,
            "androidVersion" to (Build.VERSION.RELEASE ?: ""),
            "android13Plus" to android13Plus,
            "onDeviceAvailable" to onDevice,
            "serviceAvailable" to service,
            "available" to (android13Plus && (onDevice || service)),
        )
    }

    /**
     * 把 16k 单声道 s16le PCM 的一个 VAD 人声段通过管道喂给系统 SpeechRecognizer（API 33+）。
     * 优先使用设备端识别；没有设备端服务时退回系统默认识别。
     */
    private fun systemAsrSegment(
        pcmPath: String,
        startSample: Long,
        endSample: Long,
        language: String,
        result: MethodChannel.Result,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.error("SYSTEM_ASR_UNAVAILABLE", "系统语音识别需要 Android 13 及以上", null)
            return
        }
        val file = File(pcmPath)
        if (!file.isFile) {
            result.error("SYSTEM_ASR_UNAVAILABLE", "找不到解码后的音频文件", null)
            return
        }
        val totalBytes = file.length()
        val startByte = (startSample.coerceAtLeast(0L) * 2L).coerceAtMost(totalBytes)
        val endByte = (endSample.coerceAtLeast(startSample) * 2L).coerceAtMost(totalBytes)
        if (endByte <= startByte) {
            result.success("")
            return
        }
        if (!isSystemAsrAvailable()) {
            result.error("SYSTEM_ASR_UNAVAILABLE", "当前手机没有可用的系统语音识别服务", null)
            return
        }

        val mainHandler = Handler(Looper.getMainLooper())
        val responded = AtomicBoolean(false)
        val parts = ArrayList<String>()
        var readFd: ParcelFileDescriptor? = null
        var recognizer: SpeechRecognizer? = null
        var timeout: Runnable? = null

        fun cleanup() {
            timeout?.let { mainHandler.removeCallbacks(it) }
            try {
                recognizer?.setRecognitionListener(null)
            } catch (_: Exception) {
            }
            try {
                recognizer?.destroy()
            } catch (_: Exception) {
            }
            try {
                readFd?.close()
            } catch (_: Exception) {
            }
        }

        fun joinParts(): String {
            val cleaned = parts.map { it.trim() }.filter { it.isNotEmpty() }
            if (cleaned.isEmpty()) return ""
            return cleaned.joinToString(if (language.startsWith("zh")) "" else " ")
        }

        fun finishSuccess(text: String) {
            if (!responded.compareAndSet(false, true)) return
            cleanup()
            result.success(text)
        }

        fun finishError(code: String, message: String) {
            if (!responded.compareAndSet(false, true)) return
            cleanup()
            result.error(code, message, null)
        }

        val listener = object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onPartialResults(partialResults: Bundle?) {}
            override fun onEvent(eventType: Int, params: Bundle?) {}

            override fun onError(error: Int) {
                mainHandler.post {
                    if (error == SpeechRecognizer.ERROR_NO_MATCH ||
                        error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT
                    ) {
                        finishSuccess(joinParts())
                        return@post
                    }
                    val mapped = mapSystemAsrError(error)
                    finishError(mapped.first, mapped.second)
                }
            }

            override fun onResults(results: Bundle?) {
                mainHandler.post {
                    val list = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    if (parts.isEmpty() && !list.isNullOrEmpty()) {
                        val text = list[0].trim()
                        if (text.isNotEmpty()) parts.add(text)
                    }
                    finishSuccess(joinParts())
                }
            }

            override fun onSegmentResults(segmentResults: Bundle) {
                mainHandler.post {
                    val list = segmentResults.getStringArrayList(
                        SpeechRecognizer.RESULTS_RECOGNITION
                    )
                    if (!list.isNullOrEmpty()) {
                        val text = list[0].trim()
                        if (text.isNotEmpty()) parts.add(text)
                    }
                }
            }

            override fun onEndOfSegmentedSession() {
                mainHandler.post { finishSuccess(joinParts()) }
            }
        }

        try {
            val pipe = ParcelFileDescriptor.createPipe()
            readFd = pipe[0]
            val writeFd = pipe[1]

            // 后台线程分段喂 PCM；写端关闭后系统识别服务收到 EOF 结束本段。
            Thread {
                try {
                    ParcelFileDescriptor.AutoCloseOutputStream(writeFd).use { out ->
                        FileInputStream(file).use { input ->
                            skipFully(input, startByte)
                            val buffer = ByteArray(8192)
                            var remaining = endByte - startByte
                            while (remaining > 0) {
                                val want = minOf(buffer.size.toLong(), remaining).toInt()
                                val read = input.read(buffer, 0, want)
                                if (read <= 0) break
                                out.write(buffer, 0, read)
                                remaining -= read
                            }
                            out.flush()
                        }
                    }
                } catch (_: Exception) {
                    // 识别服务提前关闭管道或超时取消，主流程通过回调收尾。
                }
            }.start()

            val context = applicationContext
            recognizer = if (SpeechRecognizer.isOnDeviceRecognitionAvailable(context)) {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
            } else {
                SpeechRecognizer.createSpeechRecognizer(context)
            }
            recognizer!!.setRecognitionListener(listener)
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                )
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, language)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, readFd)
                putExtra(
                    RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING,
                    AudioFormat.ENCODING_PCM_16BIT
                )
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, 16000)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
                putExtra(
                    RecognizerIntent.EXTRA_SEGMENTED_SESSION,
                    RecognizerIntent.EXTRA_AUDIO_SOURCE
                )
                putExtra(
                    RecognizerIntent.EXTRA_ENABLE_FORMATTING,
                    RecognizerIntent.FORMATTING_OPTIMIZE_QUALITY
                )
            }
            val durationSec = (endByte - startByte) / 32000.0
            val timeoutMs = ((durationSec + 15.0).coerceAtLeast(20.0) * 1000.0)
                .toLong()
                .coerceAtMost(90_000L)
            val timeoutRunnable = Runnable {
                finishError("SYSTEM_ASR_TIMEOUT", "系统语音识别超时，请重试")
            }
            timeout = timeoutRunnable
            mainHandler.postDelayed(timeoutRunnable, timeoutMs)
            recognizer.startListening(intent)
        } catch (e: Exception) {
            finishError("SYSTEM_ASR_FAILED", "系统语音识别启动失败：${e.message ?: "未知错误"}")
        }
    }

    private fun mapSystemAsrError(code: Int): Pair<String, String> {
        return when (code) {
            SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED ->
                "SYSTEM_ASR_LANGUAGE" to "手机缺少系统离线语言包（错误 12），系统语音识别不可用"
            SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE ->
                "SYSTEM_ASR_LANGUAGE" to "系统离线语言包不可用（错误 13），请先在系统设置下载中文语音包"
            SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT ->
                "SYSTEM_ASR_NETWORK" to "系统语音识别网络不可用（错误 $code），该机型可能未安装离线语言包"
            SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT ->
                "SYSTEM_ASR_NO_MATCH" to "未识别到内容"
            SpeechRecognizer.ERROR_RECOGNIZER_BUSY ->
                "SYSTEM_ASR_BUSY" to "系统语音识别正忙，请稍后重试"
            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS ->
                "SYSTEM_ASR_PERMISSION" to "系统语音识别权限不足"
            SpeechRecognizer.ERROR_AUDIO ->
                "SYSTEM_ASR_AUDIO" to "系统语音识别读取音频失败（错误 3）"
            else -> "SYSTEM_ASR_FAILED" to "系统语音识别失败（错误 $code）"
        }
    }

    private fun skipFully(input: FileInputStream, bytes: Long) {
        var remaining = bytes
        while (remaining > 0) {
            val skipped = input.skip(remaining)
            if (skipped > 0) {
                remaining -= skipped
                continue
            }
            if (input.read() < 0) break
            remaining -= 1
        }
    }


    /** 供本地 ASR 根据核心数与内存自动选择并行识别线程数。 */
    private fun asrDeviceProfile(): Map<String, Any> {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mi = ActivityManager.MemoryInfo()
        am.getMemoryInfo(mi)
        return mapOf(
            "cores" to Runtime.getRuntime().availableProcessors(),
            "totalRamMb" to (mi.totalMem / (1024L * 1024L)).toInt(),
            "lowRam" to am.isLowRamDevice,
        )
    }
    private fun uniqueFile(dir: File, fileName: String): File {
        var file = File(dir, fileName)
        if (!file.exists()) return file
        val dot = fileName.lastIndexOf('.')
        val base = if (dot > 0) fileName.substring(0, dot) else fileName
        val ext = if (dot > 0) fileName.substring(dot) else ""
        var i = 1
        while (file.exists()) {
            file = File(dir, "$base($i)$ext")
            i++
        }
        return file
    }
}
