package com.itsupergod.xingli

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** 只为应用更新缓存目录里的安装包生成可临时授权的 URI。 */
class UpdateApkFileProvider : FileProvider()

/**
 * 应用内更新：把下载到缓存目录的 APK 交给系统安装器。
 *
 * 方法通道 `com.itsupergod.xingli/app_update`，返回字符串状态：
 * `started` / `permission_required` / `missing_file` / `failed`。
 */
class AppUpdatePlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private var activity: Activity? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "installApk" -> installApk(call.argument<String>("path"), result)
            "openInstallPermissionSettings" -> openInstallPermissionSettings(result)
            else -> result.notImplemented()
        }
    }

    private fun installApk(path: String?, result: MethodChannel.Result) {
        val host = activity
        if (host == null) {
            result.success("failed")
            return
        }
        if (path.isNullOrBlank()) {
            result.success("missing_file")
            return
        }
        // 只允许缓存目录里的文件，避免被伪造路径读取任意文件。
        val root = host.cacheDir.canonicalFile
        val file = try {
            File(path).canonicalFile
        } catch (_: Exception) {
            null
        }
        if (file == null ||
            !file.path.startsWith(root.path + File.separator) ||
            !file.isFile
        ) {
            result.success("missing_file")
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !host.packageManager.canRequestPackageInstalls()
        ) {
            result.success("permission_required")
            return
        }
        try {
            val uri = FileProvider.getUriForFile(host, "${host.packageName}.update_apk", file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            host.startActivity(intent)
            result.success("started")
        } catch (_: ActivityNotFoundException) {
            result.success("failed")
        } catch (_: IllegalArgumentException) {
            // FileProvider 路径没有配置好时不能把安装包交给系统。
            result.success("failed")
        } catch (_: Exception) {
            result.success("failed")
        }
    }

    private fun openInstallPermissionSettings(result: MethodChannel.Result) {
        val host = activity
        if (host == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            result.success(null)
            return
        }
        val intent = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:${host.packageName}"),
        )
        try {
            host.startActivity(intent)
        } catch (_: ActivityNotFoundException) {
            // 个别 ROM 没有这个页面，界面会提示去系统设置里手动允许。
        } catch (_: Exception) {
            // 拉不起设置页不影响重试，界面会保留授权提示。
        }
        result.success(null)
    }

    companion object {
        private const val CHANNEL = "com.itsupergod.xingli/app_update"
    }
}
