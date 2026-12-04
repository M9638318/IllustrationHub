package com.comicreader.comic_reader

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.illustrationhub/artwork_gallery"
        private const val WRITE_PERMISSION_REQUEST = 4107
    }

    private data class PendingSave(
        val path: String,
        val displayName: String,
        val mimeType: String,
        val result: MethodChannel.Result,
    )

    private var pendingSave: PendingSave? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "saveImage") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                val displayName = call.argument<String>("displayName")
                val mimeType = call.argument<String>("mimeType") ?: "image/jpeg"
                if (path.isNullOrBlank() || displayName.isNullOrBlank()) {
                    result.error("invalid_arguments", "图片路径或文件名为空", null)
                    return@setMethodCallHandler
                }
                val request = PendingSave(path, displayName, mimeType, result)
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
                    checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
                ) {
                    pendingSave = request
                    requestPermissions(
                        arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                        WRITE_PERMISSION_REQUEST,
                    )
                    return@setMethodCallHandler
                }
                saveToGallery(request)
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != WRITE_PERMISSION_REQUEST) return
        val request = pendingSave ?: return
        pendingSave = null
        if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            saveToGallery(request)
        } else {
            request.result.error("permission_denied", "需要存储权限才能保存到系统相册", null)
        }
    }

    private fun saveToGallery(request: PendingSave) {
        val source = File(request.path)
        if (!source.exists() || !source.isFile) {
            request.result.error("source_missing", "原图缓存文件不存在", null)
            return
        }
        try {
            val savedLocation = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                saveWithMediaStore(source, request.displayName, request.mimeType)
            } else {
                saveLegacy(source, request.displayName, request.mimeType)
            }
            request.result.success(savedLocation)
        } catch (error: Exception) {
            request.result.error("gallery_save_failed", error.message ?: "保存图片失败", null)
        }
    }

    private fun saveWithMediaStore(source: File, displayName: String, mimeType: String): String {
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, displayName)
            put(MediaStore.Images.Media.MIME_TYPE, mimeType)
            put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/IllustrationHub")
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val resolver = contentResolver
        val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("无法创建相册图片记录")
        try {
            val output = resolver.openOutputStream(uri)
                ?: throw IllegalStateException("无法打开相册写入流")
            output.use { stream -> FileInputStream(source).use { input -> input.copyTo(stream) } }
            val completed = ContentValues().apply {
                put(MediaStore.Images.Media.IS_PENDING, 0)
            }
            resolver.update(uri, completed, null, null)
            return uri.toString()
        } catch (error: Exception) {
            resolver.delete(uri, null, null)
            throw error
        }
    }

    @Suppress("DEPRECATION")
    private fun saveLegacy(source: File, displayName: String, mimeType: String): String {
        val pictures = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
        val folder = File(pictures, "IllustrationHub")
        if (!folder.exists() && !folder.mkdirs()) {
            throw IllegalStateException("无法创建 Pictures/IllustrationHub 目录")
        }
        val target = File(folder, displayName)
        FileInputStream(source).use { input -> target.outputStream().use { output -> input.copyTo(output) } }
        MediaScannerConnection.scanFile(this, arrayOf(target.absolutePath), arrayOf(mimeType), null)
        return target.absolutePath
    }
}
