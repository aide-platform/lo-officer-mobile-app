package com.bel.liaison_officer

import android.util.Base64

/**
 * The names the device checks look for, stored encoded so a decompiled APK does not list them
 * (VAPT CWE-656). This only slows a reader down; the server-side attestation is the real control.
 *
 * To add a value: XOR byte i of the UTF-8 text with (i * 31 + 0x5A + length) and encode as Base64.
 */
internal object Hidden {
    // /system/bin/su, /system/xbin/su, /sbin/su, /system/su, /system/bin/.ext/su, /system/usr/we-
    // need-root/su, /system/app/Superuser.apk, /data/local/su, /data/local/bin/su,
    // /data/local/xbin/su, /su/bin/su, /system/sbin/su, /vendor/bin/su, /cache/su, /dev/su
    const val SU_PATHS =
        "ZxT/1rCGbw4iNhCyz66GNksuBeHRvt1pUiYAot++liZbJQ/ri7CXfQ9MJw7o3rfWa0IqWufKoYV1QmEP" +
            "5cXlx21fMkr31r7Oc2ZNKRn2layLZRkiEb7ctJVrAz8D5N7mm3Jaahf60bWFkjFcLAu16q2Hc0chAPfD" +
            "/o5+RjBE7si8hilJKwDjze+si2ETPxvt2fiaelcyHr7SpoAiXz4WpsymkmQLLw3iwdPxhX5SNFbrwqra" +
            "Z0Z9E/nB4Z55V2Ua8dSygGkMMQPp8ZGuiWcVLx350rqGPFA4HqDduJAkSSgL78Pql3ZebgQa6JKvjg=="

    // com.topjohnwu.magisk, io.github.huskydg.magisk, io.github.vvb2060.magisk,
    // eu.chainfire.supersu, com.noshufou.android.su, com.koushikdutta.superuser,
    // com.thirdparty.superuser, com.yellowes.su, me.weishu.kernelsu,
    // de.robv.android.xposed.installer, org.lsposed.manager
    const val ROOT_PACKAGES =
        "Ohf6mKGbY1g+GOHZuMJmSy4B9M25jWwMJgkL9si+1XJMKxzv0bPdf1A3Bv3GsIJlBy8O8s2xgSxXNj1M" +
            "rYrr1HRZMB/m36+XZB4sBuzFpYxgWiJI9tGzh3NTSiIe89b0l3dEPgDy3KffcUEqH+PCrsd7UjoG687s" +
            "im9qTTUV8N6sjGNXewfmwrSCel0oHvfJpoUpUi0N8caxgY1qRHII78m9hWNGMQHu0r+CIFQpB+bGv4J1" +
            "CzcW/syl8Yl4VSgS7Ja8k2daNh7ixbOKaAI5Beve6YdrQDEN6MSRpo1zSD8dtt64hmBSPh313bKCfkxk" +
            "BfvXqZZhR2wM4fHfuplp"

    // Android SDK built for
    const val ANDROID_SDK_BUILT_FOR =
        "LuDJvoRjTWg0wu7kgXdILCte+9Op"

    // de.robv.android.xposed.XposedBridge
    const val DE_ROBV_ANDROID_XPOSED_XPOSEDBRIDGE =
        "GfmVqJZ6QXgU+tegnnlLYBX8xLmMbAkeFevQp4VCbVc5G/4="

    // Emulator
    const val EMULATOR_MODEL =
        "J+zV07+Jc0k="

    // frida
    const val FRIDA =
        "OQz02Lo="

    // gdbus
    const val GDBUS =
        "OBr/yag="

    // generic
    const val GENERIC =
        "BuXx26+VeA=="

    // Genymotion
    const val GENYMOTION =
        "I+bMuI2QalQzFQ=="

    // getprop
    const val GETPROP =
        "BuXrzq+Taw=="

    // gmain
    const val GMAIN =
        "OBP81bU="

    // goldfish
    const val GOLDFISH =
        "Be7M27iUb1M="

    // gum-js
    const val GUM_JS =
        "BwrzkLaI"

    // gum-js-loop
    const val GUM_JS_LOOP =
        "AvHO74tzMlIyE+s="

    // lspd
    const val LSPD =
        "Mg7s3w=="

    // magisk
    const val MAGISK =
        "DR751K+Q"

    // pool-frida
    const val POOL_FRIDA =
        "FOzNrc2ZbFQ4Gg=="

    // /proc/self/maps
    const val PROC_SELF_MAPS =
        "RvjVqYYrUCcN5rDTvIxo"

    // /proc/self/mounts
    const val PROC_SELF_MOUNTS =
        "RPrbp4QpViEP5I6tsItzSCg="

    // /proc/self/task
    const val PROC_SELF_TASK =
        "RvjVqYYrUCcN5rDKvI9w"

    // ranchu
    const val RANCHU =
        "Eh7w3rSO"

    // ro.debuggable
    const val RO_DEBUGGABLE =
        "FemLoIZgVCc4H//Qvg=="

    // ro.secure
    const val RO_SECURE =
        "Ee2Ps7qdaE4+"

    // sdk_gphone
    const val SDK_GPHONE =
        "F+fJnoePdlIyHg=="

    // test-keys
    const val TEST_KEYS =
        "F+fStPKVeEUo"

    // userdebug
    const val USERDEBUG =
        "FvHEsrubf0k8"

    // vbox
    const val VBOX =
        "KB/zww=="

    // XposedBridge
    const val XPOSEDBRIDGE =
        "PvXLsIdlYk03Gfve"

    fun decode(encoded: String): String {
        val bytes = Base64.decode(encoded, Base64.NO_WRAP)
        for (i in bytes.indices) {
            bytes[i] = (bytes[i].toInt() xor (i * 31 + 0x5A + bytes.size)).toByte()
        }
        return String(bytes, Charsets.UTF_8)
    }
}

internal fun String.reveal(): String = Hidden.decode(this)
