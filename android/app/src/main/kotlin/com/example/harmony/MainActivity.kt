package com.velora.harmony

import android.Manifest
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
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
    private var pendingFileOperation: PendingFileOperation? = null

    private data class PendingFileOperation(
        val result: MethodChannel.Result,
        val action: String,
        val uris: List<Uri>,
        val destinationPath: String? = null,
    )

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
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            FILE_MANAGEMENT_CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
                result.success(null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "moveAudioFile" -> {
                    val sourcePath = call.argument<String>("sourcePath")
                    val destinationPath = call.argument<String>("destinationPath")
                    if (sourcePath.isNullOrEmpty() || destinationPath.isNullOrEmpty()) {
                        result.success(false)
                    } else {
                        requestFileOperation(
                            "move",
                            listOf(sourcePath),
                            destinationPath,
                            result,
                        )
                    }
                }
                "deleteAudioFiles" -> {
                    val paths = call.argument<List<String>>("paths")
                    if (paths.isNullOrEmpty()) {
                        result.success(false)
                    } else {
                        requestFileOperation("delete", paths, null, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun requestFileOperation(
        action: String,
        paths: List<String>,
        destinationPath: String?,
        result: MethodChannel.Result,
    ) {
        if (pendingFileOperation != null) {
            result.success(false)
            return
        }
        val uris = paths.mapNotNull(::findAudioUri)
        if (uris.size != paths.size) {
            result.success(false)
            return
        }
        try {
            val request = if (action == "delete") {
                MediaStore.createDeleteRequest(contentResolver, uris)
            } else {
                MediaStore.createWriteRequest(contentResolver, uris)
            }
            pendingFileOperation = PendingFileOperation(
                result = result,
                action = action,
                uris = uris,
                destinationPath = destinationPath,
            )
            startIntentSenderForResult(
                request.intentSender,
                FILE_OPERATION_REQUEST,
                null,
                0,
                0,
                0,
            )
        } catch (error: Exception) {
            pendingFileOperation = null
            result.error("file_operation_failed", error.message, null)
        }
    }

    private fun findAudioUri(path: String): Uri? {
        val collection = MediaStore.Audio.Media.getContentUri("external")
        return contentResolver.query(
            collection,
            arrayOf(MediaStore.MediaColumns._ID),
            "${MediaStore.MediaColumns.DATA}=?",
            arrayOf(path),
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                ContentUris.withAppendedId(collection, cursor.getLong(0))
            } else {
                null
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != FILE_OPERATION_REQUEST) return
        val operation = pendingFileOperation ?: return
        pendingFileOperation = null
        if (resultCode != RESULT_OK) {
            operation.result.success(false)
            return
        }
        try {
            val succeeded = if (operation.action == "move") {
                moveMediaStoreFile(operation.uris.single(), operation.destinationPath!!)
            } else {
                operation.uris.all { !mediaStoreFileExists(it) }
            }
            operation.result.success(succeeded)
        } catch (error: Exception) {
            operation.result.error("file_operation_failed", error.message, null)
        }
    }

    private fun moveMediaStoreFile(uri: Uri, destinationPath: String): Boolean {
        val externalStoragePath = Environment.getExternalStorageDirectory().canonicalPath
        val destination = File(destinationPath).canonicalFile
        if (!destination.path.startsWith("$externalStoragePath/")) return false
        val relativeDirectory = destination.parentFile?.canonicalPath
            ?.removePrefix("$externalStoragePath/")
            ?.replace(File.separatorChar, '/')
            ?.plus("/")
            ?: return false
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, destination.name)
            put(MediaStore.MediaColumns.RELATIVE_PATH, relativeDirectory)
        }
        return contentResolver.update(uri, values, null, null) > 0 && destination.exists()
    }

    private fun mediaStoreFileExists(uri: Uri): Boolean {
        return contentResolver.query(uri, arrayOf(MediaStore.MediaColumns._ID), null, null, null)
            ?.use { it.moveToFirst() } ?: false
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
        private const val FILE_MANAGEMENT_CHANNEL = "com.velora.harmony/file_management"
        private const val WRITE_COVER_PERMISSION_REQUEST = 7412
        private const val FILE_OPERATION_REQUEST = 7413
    }
}
