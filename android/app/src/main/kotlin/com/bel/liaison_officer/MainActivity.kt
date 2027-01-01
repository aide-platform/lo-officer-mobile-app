package com.bel.liaison_officer

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {

    private val guard = IntegrityGuard(this)

    // Runs at start-up and again on every return to the app: Frida or a
    // debugger can be attached after start-up.
    override fun onResume() {
        super.onResume()
        guard.run()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AppChannels(this).register(flutterEngine.dartExecutor.binaryMessenger)
    }
}
