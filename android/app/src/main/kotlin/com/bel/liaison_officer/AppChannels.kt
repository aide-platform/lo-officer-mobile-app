package com.bel.liaison_officer

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** The calls from Dart: save or open a file, device check and attestation. */
internal class AppChannels(private val activity: Activity) {

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "saveToDownloads" -> save(call, result)
                "open" -> open(call, result)
                "openPrivate" -> openPrivate(call, result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, SECURITY_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "check" -> result.success(DeviceIntegrity.check(activity))
                "attest" -> attest(call, result)
                else -> result.notImplemented()
            }
        }
    }

    /**
     * Key attestation for the server-side device check (CIRA / VAPT
     * root-detection finding). Returns the certificate chain for the issued
     * challenge; a failure is reported as an error and, in monitor mode, logged
     * by the Dart side.
     */
    private fun attest(call: MethodCall, result: MethodChannel.Result) {
        val challenge = call.argument<ByteArray>("challenge")
        if (challenge == null || challenge.isEmpty()) {
            result.error("BAD_ARGS", "A challenge is required.", null)
            return
        }
        try {
            result.success(KeyAttestationProvider.attest(challenge))
        } catch (e: Exception) {
            result.error("ATTEST_FAILED", e.message ?: "Attestation failed.", null)
        }
    }

    // minSdk is 29 (Android 10), so files always go through MediaStore:
    // no storage permission and no direct file paths.
    private fun save(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        val rawName = call.argument<String>("name")
        val mime = call.argument<String>("mime") ?: "application/octet-stream"
        if (bytes == null || rawName.isNullOrBlank()) {
            result.error("BAD_ARGS", "File name and bytes are required.", null)
            return
        }
        // Names can come from the server (help desk attachments), so never
        // let one carry a folder path.
        val name = safeFileName(rawName)
        try {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name)
                put(MediaStore.Downloads.MIME_TYPE, mime)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = activity.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Could not create the file in Downloads.")
            activity.contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw IllegalStateException("Could not write the file in Downloads.")
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            activity.contentResolver.update(uri, values, null, null)
            result.success(uri.toString())
        } catch (e: Exception) {
            result.error("SAVE_FAILED", e.message ?: "Could not save the file.", null)
        }
    }

    private fun open(call: MethodCall, result: MethodChannel.Result) {
        val uri = call.argument<String>("uri")
        val mime = call.argument<String>("mime") ?: "*/*"
        if (uri.isNullOrBlank()) {
            result.success(false)
            return
        }
        result.success(view(Uri.parse(uri), mime))
    }

    /**
     * Opens a file that Dart wrote to the app's private attachments folder.
     * The viewer app gets read access to this one file only, so no copy is
     * left in shared storage (VAPT LO-R1-31).
     */
    private fun openPrivate(call: MethodCall, result: MethodChannel.Result) {
        val name = call.argument<String>("name")
        val mime = call.argument<String>("mime") ?: "*/*"
        if (name.isNullOrBlank()) {
            result.success(false)
            return
        }
        val file = File(File(activity.cacheDir, "attachments"), safeFileName(name))
        if (!file.isFile) {
            result.success(false)
            return
        }
        val authority = "${activity.packageName}.attachments"
        result.success(view(FileProvider.getUriForFile(activity, authority, file), mime))
    }

    private fun view(uri: Uri, mime: String): Boolean {
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            activity.startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    /**
     * Last path segment only, with characters that are unsafe in file names
     * replaced. Falls back to "download" when nothing usable is left.
     */
    private fun safeFileName(raw: String): String {
        val last = raw.replace('\\', '/').substringAfterLast('/')
        val cleaned = last
            .replace(Regex("[\\u0000-\\u001F:*?\"<>|]"), "_")
            .trim()
            .trimStart('.')
            .take(150)
        return cleaned.ifBlank { "download" }
    }

    private companion object {
        const val CHANNEL = "com.bel.liaison_officer/downloads"
        const val SECURITY_CHANNEL = "com.bel.liaison_officer/security"
    }
}
