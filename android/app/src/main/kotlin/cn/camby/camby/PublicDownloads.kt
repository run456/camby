package cn.camby.camby

import android.content.ContentValues
import android.content.Context
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

/**
 * v2.0.111：把 App 生成的文件（GIF / 字幕）写进手机公共 Download/Camby 目录。
 *
 * 采用 MediaStore.Downloads（Android 10 / API 29+）两段式写入：
 *  - 免存储权限、不弹授权框，符合用户选择的「直接写入」方式；
 *  - IS_PENDING=1 期间其他 App 不可见，写完置 0 提交；
 *  - 只从 Dart 接收**源文件路径字符串**（Dart 已写好到 cache），Kotlin 侧流式
 *    copy，避免经 MethodChannel 传字节触发 Binder 1MB 上限。
 *
 * API < 29（Android 9）写公共 Download 必须声明 WRITE_EXTERNAL_STORAGE 并弹
 * 运行时权限，与「免授权」约束冲突，因此直接返回 fallback=true，由 Dart 端
 * 降级到 App 外部私有目录 —— 不崩、不弹权限。
 */
object PublicDownloads {
    private const val CHANNEL = "cn.camby.camby/storage"
    private const val SUB_DIR = "Camby"

    fun register(messenger: BinaryMessenger, appContext: Context) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveToDownloads" -> result.success(saveToDownloads(call, appContext))
                else -> result.notImplemented()
            }
        }
    }

    private fun saveToDownloads(call: MethodCall, context: Context): Map<String, Any?> {
        val sourcePath = call.argument<String>("sourcePath")
        val displayName = call.argument<String>("displayName")
        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
        val relativeSubDir = call.argument<String>("relativeSubDir") ?: SUB_DIR

        if (sourcePath.isNullOrEmpty() || displayName.isNullOrEmpty()) {
            return fallback("缺少 sourcePath / displayName")
        }
        val source = File(sourcePath)
        if (!source.exists() || source.length() <= 0) {
            return fallback("源文件不存在或为空：$sourcePath")
        }

        // Android 9 及更早：不申请存储权限，交回 Dart 降级处理。
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return fallback("Android 9 及以下不申请存储权限，走降级")
        }

        return try {
            writeViaMediaStore(context, source, displayName, mimeType, relativeSubDir)
        } catch (e: Throwable) {
            fallback("MediaStore 写入失败：$e")
        }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun writeViaMediaStore(
        context: Context,
        source: File,
        displayName: String,
        mimeType: String,
        relativeSubDir: String,
    ): Map<String, Any?> {
        val resolver = context.contentResolver
        val subPath = if (relativeSubDir.isBlank()) {
            Environment.DIRECTORY_DOWNLOADS
        } else {
            "${Environment.DIRECTORY_DOWNLOADS}/$relativeSubDir"
        }

        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
            put(MediaStore.MediaColumns.RELATIVE_PATH, subPath)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }

        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: return fallback("MediaStore.insert 返回空")
        var committed = false
        try {
            resolver.openOutputStream(uri)?.use { out ->
                FileInputStream(source).use { input ->
                    input.copyTo(out, bufferSize = 64 * 1024)
                }
            } ?: return fallback("openOutputStream 返回空")

            val done = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            resolver.update(uri, done, null, null)
            committed = true

            // 触发一次媒体扫描，确保文件管理器立即刷新可见。
            try {
                val publicPath = "${Environment.getExternalStorageDirectory().absolutePath}/" +
                    "$subPath/$displayName"
                MediaScannerConnection.scanFile(context, arrayOf(publicPath), arrayOf(mimeType), null)
            } catch (_: Throwable) {
            }

            val publicPath = "${Environment.getExternalStorageDirectory().absolutePath}/" +
                "$subPath/$displayName"
            return mapOf(
                "ok" to true,
                "fallback" to false,
                "uri" to uri.toString(),
                "displayPath" to publicPath,
            )
        } finally {
            if (!committed) {
                try {
                    resolver.delete(uri, null, null)
                } catch (_: Throwable) {
                }
            }
        }
    }

    private fun fallback(error: String): Map<String, Any?> = mapOf(
        "ok" to false,
        "fallback" to true,
        "uri" to null,
        "displayPath" to null,
        "error" to error,
    )
}
