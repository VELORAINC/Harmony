package com.velora.harmony

import android.Manifest
import android.content.ContentUris
import android.content.ContentValues
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : AudioServiceActivity() {
    private var pendingCoverResult: MethodChannel.Result? = null
    private var pendingCoverName: String? = null
    private var pendingCoverBytes: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            COVER_STORAGE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method != "saveCover") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val name = call.argument<String>("name")
            val bytes = call.argument<ByteArray>("bytes")
            if (name.isNullOrEmpty() || bytes == null) {
                result.error("invalid_cover", "Cover data is missing.", null)
                return@setMethodCallHandler
            }
            saveCover(name, bytes, result)
        }
    }

    private fun saveCover(name: String, bytes: ByteArray, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            if (pendingCoverResult != null) {
                result.error("cover_busy", "Another cover is being saved.", null)
                return
            }
            pendingCoverResult = result
            pendingCoverName = name
            pendingCoverBytes = bytes
            requestPermissions(
                arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                WRITE_COVER_PERMISSION_REQUEST,
            )
            return
        }
        completeCoverSave(name, bytes, result)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != WRITE_COVER_PERMISSION_REQUEST) return

        val result = pendingCoverResult ?: return
        val name = pendingCoverName
        val bytes = pendingCoverBytes
        pendingCoverResult = null
        pendingCoverName = null
        pendingCoverBytes = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED &&
            name != null && bytes != null
        ) {
            completeCoverSave(name, bytes, result)
        } else {
            result.error("permission_denied", "Storage permission was denied.", null)
        }
    }

    private fun completeCoverSave(
        name: String,
        bytes: ByteArray,
        result: MethodChannel.Result,
    ) {
        try {
            val path = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                saveCoverWithMediaStore(name, bytes)
            } else {
                saveCoverWithFiles(name, bytes)
            }
            result.success(path)
        } catch (error: Exception) {
            result.error("save_failed", error.message, null)
        }
    }

    private fun saveCoverWithFiles(name: String, bytes: ByteArray): String {
        val directory = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
            "Harmony",
        )
        if (!directory.exists() && !directory.mkdirs()) {
            throw IllegalStateException("Could not create Pictures/Harmony.")
        }
        File(directory, ".nomedia").createNewFile()
        val cover = File(directory, name)
        cover.writeBytes(bytes)
        return cover.absolutePath
    }

    private fun saveCoverWithMediaStore(name: String, bytes: ByteArray): String {
        val relativePath = "${Environment.DIRECTORY_PICTURES}/Harmony/"
        saveMediaStoreFile(".nomedia", relativePath, byteArrayOf(), replace = false)
        saveMediaStoreFile(name, relativePath, bytes, replace = true)
        return File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
            "Harmony/$name",
        ).absolutePath
    }

    private fun saveMediaStoreFile(
        name: String,
        relativePath: String,
        bytes: ByteArray,
        replace: Boolean,
    ) {
        val resolver = contentResolver
        val collection = MediaStore.Files.getContentUri("external")
        val selection = "${MediaStore.MediaColumns.DISPLAY_NAME}=? AND " +
            "${MediaStore.MediaColumns.RELATIVE_PATH}=?"
        val existing = resolver.query(
            collection,
            arrayOf(MediaStore.MediaColumns._ID),
            selection,
            arrayOf(name, relativePath),
            null,
        )
        existing?.use { cursor ->
            while (cursor.moveToNext()) {
                val uri = ContentUris.withAppendedId(
                    collection,
                    cursor.getLong(0),
                )
                if (replace) resolver.delete(uri, null, null) else return
            }
        }

        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "application/octet-stream")
            put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(collection, values)
            ?: throw IllegalStateException("Could not create the cover file.")
        try {
            resolver.openOutputStream(uri, "w")?.use { it.write(bytes) }
                ?: throw IllegalStateException("Could not open the cover file.")
            resolver.update(
                uri,
                ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                },
                null,
                null,
            )
        } catch (error: Exception) {
            resolver.delete(uri, null, null)
            throw error
        }
    }

    companion object {
        private const val COVER_STORAGE_CHANNEL = "com.velora.harmony/cover_storage"
        private const val WRITE_COVER_PERMISSION_REQUEST = 7412
    }
}
