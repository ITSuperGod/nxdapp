package com.itsupergod.xingli

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * 日程语音输入桥接，使用系统 [SpeechRecognizer]，不依赖第三方语音 SDK。
 *
 * 方法通道 `com.itsupergod.xingli/speech`：`available`、`requestPermission`、`start`、`stop`、`cancel`；
 * 事件通道 `com.itsupergod.xingli/speech/events` 输出 `{"type": "partial" | "final" | "error", "text": ...}`。
 *
 * 录音只在本机识别，结果直接交回 Dart；不写文件，也不上传到其他服务。
 */
class SpeechPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    PluginRegistry.RequestPermissionsResultListener {
    private lateinit var context: Context
    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private val main = Handler(Looper.getMainLooper())
    private var activityBinding: ActivityPluginBinding? = null
    private var sink: EventChannel.EventSink? = null
    private var recognizer: SpeechRecognizer? = null
    private var pendingPermission: MethodChannel.Result? = null
    private var listening = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, "com.itsupergod.xingli/speech")
        methods.setMethodCallHandler(this)
        events = EventChannel(binding.binaryMessenger, "com.itsupergod.xingli/speech/events")
        events.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        releaseRecognizer()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding = null
        pendingPermission = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "available" -> result.success(SpeechRecognizer.isRecognitionAvailable(context))
            "requestPermission" -> requestPermission(result)
            "start" -> startRecognition(result)
            "stop" -> {
                if (listening) {
                    recognizer?.stopListening()
                    listening = false
                }
                result.success(null)
            }
            "cancel" -> {
                releaseRecognizer()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun hasPermission(): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestPermission(result: MethodChannel.Result) {
        if (hasPermission()) {
            result.success(true)
            return
        }
        val activity = activityBinding?.activity
        if (activity == null || pendingPermission != null) {
            result.success(false)
            return
        }
        pendingPermission = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.RECORD_AUDIO),
            REQUEST_CODE,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val result = pendingPermission ?: return true
        pendingPermission = null
        result.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        return true
    }

    private fun startRecognition(result: MethodChannel.Result) {
        main.post {
            if (!SpeechRecognizer.isRecognitionAvailable(context)) {
                result.error("unavailable", "本机没有可用的语音识别服务", null)
                return@post
            }
            if (!hasPermission()) {
                result.error("permission_denied", "没有麦克风权限", null)
                return@post
            }
            releaseRecognizer()
            val created = try {
                createRecognizer()
            } catch (error: Exception) {
                result.error("create_failed", "无法创建语音识别器", error.message)
                return@post
            }
            if (created == null) {
                result.error("create_failed", "无法创建语音识别器", null)
                return@post
            }
            recognizer = created
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                )
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "zh-CN")
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            }
            try {
                created.startListening(intent)
                listening = true
                result.success(null)
            } catch (error: Exception) {
                releaseRecognizer()
                result.error("start_failed", "无法启动语音识别", error.message)
            }
        }
    }

    private fun createRecognizer(): SpeechRecognizer? {
        val host = activityBinding?.activity ?: context
        return SpeechRecognizer.createSpeechRecognizer(host).also {
            it.setRecognitionListener(listener)
        }
    }

    private fun releaseRecognizer() {
        listening = false
        val current = recognizer ?: return
        recognizer = null
        try {
            current.cancel()
        } catch (_: Exception) {
            // 系统服务偶发抛错时直接销毁即可。
        }
        try {
            current.destroy()
        } catch (_: Exception) {
            // 同上。
        }
    }

    private val listener = object : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) = Unit
        override fun onBeginningOfSpeech() = Unit
        override fun onRmsChanged(rmsdB: Float) = Unit
        override fun onBufferReceived(buffer: ByteArray?) = Unit
        override fun onEndOfSpeech() = Unit

        override fun onError(error: Int) {
            emit("error", errorText(error))
            releaseRecognizer()
        }

        override fun onResults(results: Bundle?) {
            val text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                ?.firstOrNull()
                ?.trim()
                .orEmpty()
            if (text.isEmpty()) {
                emit("error", "没有识别到语音内容")
            } else {
                emit("final", text)
            }
            releaseRecognizer()
        }

        override fun onPartialResults(partialResults: Bundle?) {
            val text = partialResults
                ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                ?.firstOrNull()
                ?.trim()
                .orEmpty()
            if (text.isNotEmpty()) emit("partial", text)
        }

        override fun onEvent(eventType: Int, params: Bundle?) = Unit
    }

    /** 事件统一在主线程发出，Dart 侧按顺序更新输入框。 */
    private fun emit(type: String, text: String) {
        main.post {
            sink?.success(mapOf("type" to type, "text" to text))
        }
    }

    private fun errorText(error: Int): String = when (error) {
        SpeechRecognizer.ERROR_AUDIO -> "录音出错，请重试"
        SpeechRecognizer.ERROR_CLIENT -> "语音识别已停止"
        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "没有麦克风权限"
        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT ->
            "网络异常，语音识别不可用"
        SpeechRecognizer.ERROR_NO_MATCH -> "没有听清，请再说一次"
        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "语音识别正忙，请稍后重试"
        SpeechRecognizer.ERROR_SERVER -> "语音识别服务暂不可用"
        SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "没有检测到说话声"
        else -> "语音识别未完成"
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        releaseRecognizer()
    }

    private companion object {
        const val REQUEST_CODE = 0x4c0d
    }
}
