package com.bel.liaison_officer

import android.app.Activity
import android.app.AlertDialog

/** Checks the device and stops the app on it when needed. Not in MainActivity, whose name stays readable. */
internal class IntegrityGuard(private val activity: Activity) {

    private var integrity: Map<String, Any?> = emptyMap()
    private var blockDialog: AlertDialog? = null

    fun run() {
        integrity = DeviceIntegrity.check(activity)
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
        blockDialog = AlertDialog.Builder(activity)
            .setTitle("App blocked")
            .setMessage(message)
            .setCancelable(false)
            .setPositiveButton("Close app") { _, _ -> closeApp() }
            .setOnDismissListener { closeApp() }
            .show()
    }

    private fun closeApp() {
        activity.finishAndRemoveTask()
        android.os.Process.killProcess(android.os.Process.myPid())
    }
}
