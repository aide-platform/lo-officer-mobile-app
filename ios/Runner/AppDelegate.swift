import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // CIRA audit: release builds refuse a debugger, and check the device and
    // the app every time it comes to the front (Frida or a debugger can be
    // attached after launch). FlutterSceneDelegate keeps its own scene
    // callbacks, so this listens for the notification instead of overriding.
    DeviceIntegrity.denyDebuggerAttach()
    NotificationCenter.default.addObserver(
      forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { _ in
      IntegrityBlocker.enforce()
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Device checks for lib/core/security/device_integrity.dart; same channel
    // and keys as MainActivity.kt.
    let security = FlutterMethodChannel(
      name: "com.bel.liaison_officer/security",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    security.setMethodCallHandler { call, result in
      switch call.method {
      case "check":
        result(DeviceIntegrity.check())
      case "closeApp":
        // The Dart blocking screen's only button; iOS ignores
        // SystemNavigator.pop. A security stop, so exiting is intended.
        exit(0)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
