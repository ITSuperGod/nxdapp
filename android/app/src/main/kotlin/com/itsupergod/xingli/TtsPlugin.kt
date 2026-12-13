package com.itsupergod.xingli

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.UUID

/**
 * 今日播报的系统语音合成桥，使用 Android 自带 [TextToSpeech]，不依赖第三方 SDK。
 *
 * 方法通道 `com.itsupergod.xingli/tts`：`available`、`speak`、`stop`；
 * 事件通道 `com.itsupergod.xingli/tts/events` 输出 `{"state": "start" | "done" | "stopped" | "unavailable" | "error", "message": ...}`。
 *
 * 播报文本只在本机合成，不写入文件，也不上传。默认使用系统中文女声；没有安装中文
 * 语音包时 `available` 返回 false，界面退回提示。
 */
class TtsPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private lateinit var context: Context
    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private val main = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var ready = false
    private var failed = false
    private var sink: EventChannel.EventSink? = null
    private var pendingSpeak: Pair<String, Float>? = null
    private var lastUtteranceId: String? = null
    private val pendingAvailability = mutableListOf<MethodChannel.Result>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, "com.itsupergod.xingli/tts")
        methods.setMethodCallHandler(this)
        events = EventChannel(binding.binaryMessenger, "com.itsupergod.xingli/tts/events")
        events.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        ready = false
        if (pendingAvailability.isNotEmpty()) {
            val list = pendingAvailability.toList()
            pendingAvailability.clear()
            list.forEach { it.success(false) }
        }
        pendingSpeak = null
        lastUtteranceId = null
        try {
            tts?.stop()
        } catch (_: Exception) {
            // 引擎已不可用时忽略。
        }
        try {
            tts?.shutdown()
        } catch (_: Exception) {
            // 同上。
        }
        tts = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "available" -> {
                ensureInitialized()
                when {
                    failed -> result.success(false)
                    ready -> result.success(true)
                    else -> {
                        pendingAvailability.add(result)
                        // 初始化迟迟不回调时按不可用处理，避免界面一直等待。
                        main.postDelayed({
                            if (pendingAvailability.remove(result)) result.success(false)
                        }, 3000)
                    }
                }
            }
            "speak" -> {
                val args = call.arguments as? Map<*, *>
                val text = (args?.get("text") as? String)?.trim().orEmpty()
                val rate = (args?.get("rate") as? Number)?.toFloat() ?: 1.0f
                if (text.isEmpty()) {
                    result.error("arguments", "没有可播报的内容", null)
                    return
                }
                ensureInitialized()
                if (failed) {
                    result.error("unavailable", "系统语音服务不可用", null)
                    return
                }
                if (ready) speakNow(text, rate) else pendingSpeak = text to rate
                result.success(null)
            }
            "stop" -> {
                pendingSpeak = null
                lastUtteranceId = null
                try {
                    tts?.stop()
                } catch (_: Exception) {
                    // 停止失败不影响界面回到空闲状态。
                }
                emit("stopped", null)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun ensureInitialized() {
        if (tts != null || failed) return
        // onInit 可能先于构造返回，统一切回主线程再读取 tts 字段。
        tts = TextToSpeech(context) { status -> main.post { onInit(status) } }
    }

    private fun onInit(status: Int) {
        if (failed) return
        val engine = tts ?: return
        if (status != TextToSpeech.SUCCESS) {
            failed = true
            resolveAvailability(false)
            emit("unavailable", "系统语音服务初始化失败")
            return
        }
        val language = engine.setLanguage(Locale.SIMPLIFIED_CHINESE)
        if (language == TextToSpeech.LANG_MISSING_DATA ||
            language == TextToSpeech.LANG_NOT_SUPPORTED
        ) {
            failed = true
            resolveAvailability(false)
            emit("unavailable", "系统未安装中文语音")
            return
        }
        selectVoice(engine)
        engine.setOnUtteranceProgressListener(progressListener)
        ready = true
        resolveAvailability(true)
        val queued = pendingSpeak
        pendingSpeak = null
        if (queued != null) speakNow(queued.first, queued.second)
    }

    private fun resolveAvailability(available: Boolean) {
        if (pendingAvailability.isEmpty()) return
        val list = pendingAvailability.toList()
        pendingAvailability.clear()
        list.forEach { it.success(available) }
    }

    /** 系统若提供明确标注为女声的中文音色就优先使用，否则保持系统默认中文音色。 */
    private fun selectVoice(engine: TextToSpeech) {
        val voices = try {
            engine.voices
        } catch (_: Exception) {
            null
        } ?: return
        val chinese = voices.filter {
            it.locale.language == "zh" || it.locale.language == "cmn"
        }
        val female = chinese.firstOrNull { it.name.contains("female", ignoreCase = true) }
        if (female == null) return
        try {
            engine.voice = female
        } catch (_: Exception) {
            // 个别 ROM 不允许切换音色时继续用默认值。
        }
    }

    private fun speakNow(text: String, rate: Float) {
        val engine = tts ?: return
        try {
            engine.setSpeechRate(rate.coerceIn(0.5f, 2.0f))
        } catch (_: Exception) {
            // 语速设置失败时按系统默认速度朗读。
        }
        val maxLength = TextToSpeech.getMaxSpeechInputLength().coerceAtLeast(400)
        val chunks = splitText(text, maxLength - 100)
        if (chunks.isEmpty()) return
        lastUtteranceId = null
        chunks.forEachIndexed { index, chunk ->
            val id = UUID.randomUUID().toString()
            if (index == chunks.lastIndex) lastUtteranceId = id
            val queue = if (index == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD
            engine.speak(chunk, queue, null, id)
        }
        emit("start", null)
    }

    /** 按句末标点切分长文本，避免超过系统单次朗读上限。 */
    private fun splitText(text: String, limit: Int): List<String> {
        if (text.length <= limit) return listOf(text)
        val chunks = mutableListOf<String>()
        var start = 0
        while (start < text.length) {
            var end = minOf(start + limit, text.length)
            if (end < text.length) {
                for (index in end - 1 downTo start + limit / 2) {
                    if (text[index] in "。！？；\n.!?;") {
                        end = index + 1
                        break
                    }
                }
            }
            chunks.add(text.substring(start, end))
            start = end
        }
        return chunks
    }

    private val progressListener = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String?) {
            emit("start", null)
        }

        override fun onDone(utteranceId: String?) {
            if (utteranceId != null && utteranceId == lastUtteranceId) {
                lastUtteranceId = null
                emit("done", null)
            }
        }

        @Suppress("OVERRIDE_DEPRECATION")
        override fun onError(utteranceId: String?) {
            emit("error", "语音播放失败")
        }

        override fun onError(utteranceId: String?, errorCode: Int) {
            emit("error", "语音播放失败（$errorCode）")
        }

        override fun onStop(utteranceId: String?, interrupted: Boolean) {
            emit("stopped", null)
        }
    }

    /** 事件统一在主线程发出，Dart 侧按顺序更新播报状态。 */
    private fun emit(state: String, message: String?) {
        main.post {
            sink?.success(mapOf("state" to state, "message" to message))
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }
}
