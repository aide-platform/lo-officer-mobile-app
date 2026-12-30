package com.bel.liaison_officer

import android.app.AlertDialog
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private var integrity: Map<String, Any?> = emptyMap()
    private var blockDialog: AlertDialog? = null

    // Runs at start-up and again on every return to the app: Frida or a
    // debugger can be attached after start-up.
    override fun onResume() {
        super.onResume()
        integrity = DeviceIntegrity.check(this)
        enforceIntegrity()
    }

    /**
     * Release builds on a rooted, hooked or re-signed device stop here
     * (CIRA audit). The dialog cannot be dismissed; its only button closes
     * the app. The Dart side shows a blocking screen as well, so patching
     * out one of the two is not enough.
     */
    private fun enforceIntegrity() {
        if (!DeviceIntegrity.mustBlock(integrity) || blockDialog?.isShowing == true) return
        val tampered = integrity["signatureValid"] != true
        val message = if (tampered) {
            "This copy of the app has been modified and is not the official Aero India LO app. " +
                "Uninstall it and install the app from the official source."
        } else {
            "This device is rooted or running tools that can read or change app data. " +
                "For security, the Aero India LO app cannot be used on it."
        }
        blockDialog = AlertDialog.Builder(this)
            .setTitle("App blocked")
            .setMessage(message)
            .setCancelable(false)
            .setPositiveButton("Close app") { _, _ -> closeApp() }
            .setOnDismissListener { closeApp() }
            .show()
    }

    private fun closeApp() {
        finishAndRemoveTask()
        android.os.Process.killProcess(android.os.Process.myPid())
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToDownloads" -> save(call, result)
                    "open" -> open(call, result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURITY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "check" -> result.success(DeviceIntegrity.check(this))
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
            val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Could not create the file in Downloads.")
            contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw IllegalStateException("Could not write the file in Downloads.")
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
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
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(Uri.parse(uri), mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            startActivity(intent)
            result.success(true)
        } catch (e: ActivityNotFoundException) {
            result.success(false)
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
