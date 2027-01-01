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

    private val suPaths = Hidden.SU_PATHS.reveal().split("|")
    private val rootPackages = Hidden.ROOT_PACKAGES.reveal().split("|")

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
        val emulator = isEmulator().also { if (it) reasons += why("emulator") }
        val debugger = Debug.isDebuggerConnected().also { if (it) reasons += why("debugger attached") }
        val hooked = hookReasons().also { reasons += it }.isNotEmpty()
        val debuggable =
            (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        // BuildConfig.DEBUG is compiled in; the manifest flag is not, so a
        // repackager can turn it on. A release build that says debuggable
        // has been tampered with.
        val debugBuild = BuildConfig.DEBUG
        val manifestTampered = debuggable && !debugBuild
        if (manifestTampered) reasons += why("debuggable flag added to release build")
        // A release build always has the expected certificate built in, so
        // "not configured" there means the APK was patched: fail closed.
        val signature = when {
            manifestTampered -> false
            else -> signatureMatches(context) ?: if (debugBuild) null else false
        }
        if (signature == false) reasons += why("signature mismatch (repackaged app)")

        return mapOf(
            "rooted" to rooted,
            "emulator" to emulator,
            "debuggerAttached" to debugger,
            "hooked" to hooked,
            "debuggable" to debugBuild,
            "signatureValid" to signature,
            // Only debug builds show these; R8 drops the texts from a release build.
            "reasons" to if (BuildConfig.DEBUG) reasons else emptyList<String>(),
        )
    }

    /** The reason in words, in debug builds only, so a release APK does not name its checks. */
    private fun why(text: String): String = if (BuildConfig.DEBUG) text else "x"

    private fun rootReasons(context: Context): List<String> {
        val out = mutableListOf<String>()
        if (suPaths.any { File(it).exists() }) out += why("su binary")
        if (Build.TAGS?.contains(Hidden.TEST_KEYS.reveal()) == true) out += why("test-keys build")
        val pm = context.packageManager
        val found = rootPackages.firstOrNull { pkg ->
            try {
                pm.getPackageInfo(pkg, 0)
                true
            } catch (e: PackageManager.NameNotFoundException) {
                false
            }
        }
        if (found != null) out += why("root app $found")
        // The su binary can sit in a folder the app cannot read (rooted
        // emulators keep it in /system/xbin, mode 750), so also look at the
        // build itself. Retail phones are always "user" builds with
        // ro.debuggable=0 and ro.secure=1; anything else can grant root
        // through adb.
        if (prop(Hidden.RO_DEBUGGABLE.reveal()) == "1") out += why("ro.debuggable=1")
        if (prop(Hidden.RO_SECURE.reveal()) == "0") out += why("ro.secure=0")
        val type = Build.TYPE.orEmpty()
        if (type == Hidden.USERDEBUG.reveal() || type == "eng") out += why("$type build")
        // Magisk mounts its files over the system partition.
        val mounts = try {
            File(Hidden.PROC_SELF_MOUNTS.reveal()).readText()
        } catch (e: Exception) {
            ""
        }
        if (mounts.contains(Hidden.MAGISK.reveal(), ignoreCase = true)) out += why("magisk mount")
        return out
    }

    private fun prop(name: String): String = try {
        val process = ProcessBuilder(Hidden.GETPROP.reveal(), name).redirectErrorStream(true).start()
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
        return fp.startsWith(Hidden.GENERIC.reveal()) || fp.contains("emulator") || fp.contains(Hidden.SDK_GPHONE.reveal()) ||
            model.contains(Hidden.EMULATOR_MODEL.reveal()) || model.contains(Hidden.ANDROID_SDK_BUILT_FOR.reveal()) ||
            hardware == Hidden.GOLDFISH.reveal() || hardware == Hidden.RANCHU.reveal() || hardware.contains(Hidden.VBOX.reveal()) ||
            product.startsWith("sdk") || product.contains("emulator") ||
            Build.MANUFACTURER.orEmpty().contains(Hidden.GENYMOTION.reveal()) ||
            Build.BRAND.orEmpty().startsWith(Hidden.GENERIC.reveal())
    }

    private fun hookReasons(): List<String> {
        val out = mutableListOf<String>()
        val maps = try {
            File(Hidden.PROC_SELF_MAPS.reveal()).readText()
        } catch (e: Exception) {
            ""
        }
        val fridaInMemory = maps.contains(Hidden.FRIDA.reveal(), ignoreCase = true) ||
            maps.contains(Hidden.GUM_JS.reveal(), ignoreCase = true)
        if (fridaInMemory) out += why("frida")
        val fridaThreads = try {
            File(Hidden.PROC_SELF_TASK.reveal()).listFiles()?.any { task ->
                val name = File(task, "comm").takeIf { it.exists() }?.readText()?.trim().orEmpty()
                name == Hidden.GUM_JS_LOOP.reveal() || name == Hidden.GMAIN.reveal() || name == Hidden.GDBUS.reveal() || name == Hidden.POOL_FRIDA.reveal()
            } ?: false
        } catch (e: Exception) {
            false
        }
        if (fridaThreads && !fridaInMemory) out += why("frida")
        if (maps.contains(Hidden.XPOSEDBRIDGE.reveal()) || maps.contains(Hidden.LSPD.reveal()) || classExists(Hidden.DE_ROBV_ANDROID_XPOSED_XPOSEDBRIDGE.reveal())) {
            out += why("xposed")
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
