package com.bel.liaison_officer

import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.Debug
import java.io.File
import java.security.MessageDigest

/**
 * On-device checks for a rooted, emulated, debugged, hooked or re-signed app
 * (VAPT HIGH-05, CIRA audit). Runs locally; nothing leaves the phone.
 * Release builds stop on a rooted, hooked or re-signed device: MainActivity
 * shows a dialog that only closes the app, and the Dart gate shows a blocking
 * screen. A skilled attacker can still hide from local checks, so the server
 * stays the real gate.
 */
object DeviceIntegrity {

    private val suPaths = listOf(
        "/system/bin/su", "/system/xbin/su", "/sbin/su", "/system/su",
        "/system/bin/.ext/su", "/system/usr/we-need-root/su", "/system/app/Superuser.apk",
        "/data/local/su", "/data/local/bin/su", "/data/local/xbin/su", "/su/bin/su",
        "/system/sbin/su", "/vendor/bin/su", "/cache/su", "/dev/su",
    )

    private val rootPackages = listOf(
        "com.topjohnwu.magisk", "io.github.huskydg.magisk", "io.github.vvb2060.magisk",
        "eu.chainfire.supersu", "com.noshufou.android.su", "com.koushikdutta.superuser",
        "com.thirdparty.superuser", "com.yellowes.su", "me.weishu.kernelsu",
        "de.robv.android.xposed.installer", "org.lsposed.manager",
    )

    /**
     * True when a release build must stop: rooted, hooked, re-signed, or
     * debugged from outside (CIRA audit: block, not warn). Debug builds of
     * the app itself are never blocked.
     */
    fun mustBlock(result: Map<String, Any?>): Boolean {
        if (BuildConfig.DEBUG) return false
        return result["rooted"] == true ||
            result["hooked"] == true ||
            result["signatureValid"] != true ||
            result["debuggerAttached"] == true
    }

    fun check(context: Context): Map<String, Any?> {
        val reasons = mutableListOf<String>()

        val rooted = rootReasons(context).also { reasons += it }.isNotEmpty()
        val emulator = isEmulator().also { if (it) reasons += "emulator" }
        val debugger = Debug.isDebuggerConnected().also { if (it) reasons += "debugger attached" }
        val hooked = hookReasons().also { reasons += it }.isNotEmpty()
        val debuggable =
            (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        // BuildConfig.DEBUG is compiled in; the manifest flag is not, so a
        // repackager can turn it on. A release build that says debuggable
        // has been tampered with.
        val debugBuild = BuildConfig.DEBUG
        val manifestTampered = debuggable && !debugBuild
        if (manifestTampered) reasons += "debuggable flag added to release build"
        // A release build always has the expected certificate built in, so
        // "not configured" there means the APK was patched: fail closed.
        val signature = when {
            manifestTampered -> false
            else -> signatureMatches(context) ?: if (debugBuild) null else false
        }
        if (signature == false) reasons += "signature mismatch (repackaged app)"

        return mapOf(
            "rooted" to rooted,
            "emulator" to emulator,
            "debuggerAttached" to debugger,
            "hooked" to hooked,
            "debuggable" to debugBuild,
            "signatureValid" to signature,
            "reasons" to reasons,
        )
    }

    private fun rootReasons(context: Context): List<String> {
        val out = mutableListOf<String>()
        if (suPaths.any { File(it).exists() }) out += "su binary"
        if (Build.TAGS?.contains("test-keys") == true) out += "test-keys build"
        val pm = context.packageManager
        val found = rootPackages.firstOrNull { pkg ->
            try {
                pm.getPackageInfo(pkg, 0)
                true
            } catch (e: PackageManager.NameNotFoundException) {
                false
            }
        }
        if (found != null) out += "root app $found"
        // The su binary can sit in a folder the app cannot read (rooted
        // emulators keep it in /system/xbin, mode 750), so also look at the
        // build itself. Retail phones are always "user" builds with
        // ro.debuggable=0 and ro.secure=1; anything else can grant root
        // through adb.
        if (prop("ro.debuggable") == "1") out += "ro.debuggable=1"
        if (prop("ro.secure") == "0") out += "ro.secure=0"
        val type = Build.TYPE.orEmpty()
        if (type == "userdebug" || type == "eng") out += "$type build"
        // Magisk mounts its files over the system partition.
        val mounts = try {
            File("/proc/self/mounts").readText()
        } catch (e: Exception) {
            ""
        }
        if (mounts.contains("magisk", ignoreCase = true)) out += "magisk mount"
        return out
    }

    private fun prop(name: String): String = try {
        val process = ProcessBuilder("getprop", name).redirectErrorStream(true).start()
        process.inputStream.bufferedReader().use { it.readText().trim() }
            .also { process.waitFor() }
    } catch (e: Exception) {
        ""
    }

    private fun isEmulator(): Boolean {
        val fp = Build.FINGERPRINT.orEmpty()
        val model = Build.MODEL.orEmpty()
        val product = Build.PRODUCT.orEmpty()
        val hardware = Build.HARDWARE.orEmpty()
        return fp.startsWith("generic") || fp.contains("emulator") || fp.contains("sdk_gphone") ||
            model.contains("Emulator") || model.contains("Android SDK built for") ||
            hardware == "goldfish" || hardware == "ranchu" || hardware.contains("vbox") ||
            product.startsWith("sdk") || product.contains("emulator") ||
            Build.MANUFACTURER.orEmpty().contains("Genymotion") ||
            Build.BRAND.orEmpty().startsWith("generic")
    }

    private fun hookReasons(): List<String> {
        val out = mutableListOf<String>()
        val maps = try {
            File("/proc/self/maps").readText()
        } catch (e: Exception) {
            ""
        }
        if (maps.contains("frida", ignoreCase = true) || maps.contains("gum-js", ignoreCase = true)) {
            out += "frida"
        }
        val fridaThreads = try {
            File("/proc/self/task").listFiles()?.any { task ->
                val name = File(task, "comm").takeIf { it.exists() }?.readText()?.trim().orEmpty()
                name == "gum-js-loop" || name == "gmain" || name == "gdbus" || name == "pool-frida"
            } ?: false
        } catch (e: Exception) {
            false
        }
        if (fridaThreads && "frida" !in out) out += "frida"
        if (maps.contains("XposedBridge") || maps.contains("lspd") || classExists("de.robv.android.xposed.XposedBridge")) {
            out += "xposed"
        }
        return out
    }

    private fun classExists(name: String): Boolean = try {
        Class.forName(name)
        true
    } catch (e: Throwable) {
        false
    }

    /**
     * True when the APK is signed with the release key it was built for,
     * false when it was re-signed, null when no release key was configured
     * at build time (debug / unsigned builds).
     */
    private fun signatureMatches(context: Context): Boolean? {
        // Our release key, plus the Play App Signing key when one is configured.
        val expected = BuildConfig.RELEASE_CERT_SHA256.split(",")
            .map { it.trim().uppercase() }.filter { it.isNotEmpty() }.toSet()
        if (expected.isEmpty()) return null
        return try {
            val info = context.packageManager.getPackageInfo(
                context.packageName,
                PackageManager.GET_SIGNING_CERTIFICATES,
            )
            val signers = info.signingInfo?.apkContentsSigners ?: return false
            val digest = MessageDigest.getInstance("SHA-256")
            signers.any { sig ->
                digest.digest(sig.toByteArray()).joinToString("") { "%02X".format(it) } in expected
            }
        } catch (e: Exception) {
            false
        }
    }
}
