package com.shashvat.arclo

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

class MainActivity : FlutterActivity() {
    private val folderRequestCode = 27461
    private val notificationRequestCode = 27462
    private var folderResult: MethodChannel.Result? = null
    private var notificationResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "arclo/recording_permissions")
            .setMethodCallHandler { call, result ->
                if (call.method == "requestNotifications") requestRecordingNotifications(result)
                else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "arclo/trip_folder")
            .setMethodCallHandler { call, result ->
                if (call.method != "pickExportFolder") {
                    result.notImplemented()
                } else if (folderResult != null) {
                    result.error("picker_busy", "A folder picker is already open.", null)
                } else {
                    openFolderPicker(result)
                }
            }
    }

    private fun requestRecordingNotifications(result: MethodChannel.Result) {
        val preferences = getPreferences(MODE_PRIVATE)
        val requested = "recording_notification_requested"
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED ||
            preferences.getBoolean(requested, false) || notificationResult != null
        ) {
            result.success(null)
            return
        }
        notificationResult = result
        try {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationRequestCode)
            preferences.edit().putBoolean(requested, true).apply()
        } catch (_: IllegalStateException) {
            notificationResult = null
            result.success(null)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != notificationRequestCode) return
        val result = notificationResult
        notificationResult = null
        result?.success(null)
    }

    @Suppress("DEPRECATION")
    private fun openFolderPicker(result: MethodChannel.Result) {
        folderResult = result
        try {
            startActivityForResult(
                Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
                folderRequestCode,
            )
        } catch (error: Exception) {
            folderResult = null
            result.error("folder_picker", error.message, null)
        }
    }

    @Deprecated("Receives the result of the platform folder picker.")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != folderRequestCode) return
        val result = folderResult ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            folderResult = null
            result.success(null)
            return
        }

        Thread {
            val staged = runCatching { copyExportFolder(uri) }
            runOnUiThread {
                folderResult = null
                staged.fold(
                    onSuccess = { result.success(it.absolutePath) },
                    onFailure = { result.error("folder_read", it.message, null) },
                )
            }
        }.start()
    }

    private data class Document(val id: String, val name: String, val isDirectory: Boolean)

    private fun children(tree: Uri, parentId: String): List<Document> {
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parentId)
        val columns = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        return contentResolver.query(uri, columns, null, null, null)?.use { cursor ->
            buildList {
                while (cursor.moveToNext()) {
                    add(Document(
                        cursor.getString(0),
                        cursor.getString(1),
                        cursor.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR,
                    ))
                }
            }
        } ?: throw IllegalStateException("Could not read the selected folder.")
    }

    private fun copyExportFolder(tree: Uri): File {
        val staging = File(cacheDir, "trip-import-${UUID.randomUUID()}")
        check(staging.mkdir()) { "Could not create a temporary import folder." }
        try {
            val preferredFiles = listOf("trip-backup.json", "trip.json", "trip.gpx")
            for ((index, document) in children(tree, DocumentsContract.getTreeDocumentId(tree)).withIndex()) {
                if (document.isDirectory) {
                    val files = children(tree, document.id).filterNot { it.isDirectory }
                    val route = preferredFiles.firstNotNullOfOrNull { name ->
                        files.firstOrNull { it.name == name }
                    } ?: continue
                    val tripFolder = File(staging, "Trip_$index").apply { mkdir() }
                    copyDocument(tree, route, tripFolder)
                } else if (document.name == "all_trips.csv") {
                    copyDocument(tree, document, staging)
                }
            }
            return staging
        } catch (error: Exception) {
            staging.deleteRecursively()
            throw error
        }
    }

    private fun copyDocument(tree: Uri, document: Document, target: File) {
        val uri = DocumentsContract.buildDocumentUriUsingTree(tree, document.id)
        val input = contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("Could not open the selected trip file.")
        input.use { source ->
            File(target, document.name).outputStream().use { source.copyTo(it) }
        }
    }
}
