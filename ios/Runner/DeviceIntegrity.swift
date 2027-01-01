import Darwin
import Foundation
import MachO
import Security
import UIKit

/// On-device checks for a jailbroken, hooked, debugged or modified app
/// (VAPT HIGH-05, CIRA audit). The iOS side of `DeviceIntegrity.kt`: the
/// result has the same keys, so the Dart gate treats both platforms alike
/// ("rooted" means jailbroken here). Runs locally; nothing leaves the phone.
///
/// Release builds stop on a jailbroken, hooked, debugged or modified copy:
/// `IntegrityBlocker` covers the app with a screen that only closes it, and
/// the Dart gate shows its own blocking screen as a second layer. A skilled
/// attacker can still hide from local checks, so the server stays the real
/// gate.
enum DeviceIntegrity {

  // MARK: Expected identity
  //
  // Kept in step with ios/Runner/Info.plist and the Xcode project by
  // test/ios_integrity_config_test.dart: a mismatch here would block every
  // user of a release build.

  static let expectedBundleId = "in.co.bel.aeroindia.lo"
  static let expectedTeamId = "T89G8W8DVG"
  static let expectedExecutable = "Runner"
  static let expectedDisplayName = "Aero India LO"
  static let expectedQuerySchemes: Set<String> = ["cydia", "sileo", "zbra", "filza"]
  static let expectedBackgroundModes: Set<String> = ["remote-notification"]

  /// Keys the app never ships with. Each one, if added, opens the app up:
  /// a cracking marker, plain HTTP, file access through Finder or the Files
  /// app, or URL schemes another app could use to drive this one.
  static let forbiddenInfoKeys = [
    "SignerIdentity", "NSAppTransportSecurity", "UIFileSharingEnabled",
    "LSSupportsOpeningDocumentsInPlace", "CFBundleURLTypes",
  ]

  // MARK: What to look for

  /// Files and folders that exist only on a jailbroken iPhone, rootful
  /// (Cydia era) and rootless (/var/jb: Dopamine, palera1n).
  private static let jailbreakPaths = [
    "/Applications/Cydia.app", "/Applications/Sileo.app", "/Applications/Zebra.app",
    "/Applications/Installer.app", "/Applications/Filza.app", "/Applications/NewTerm.app",
    "/Applications/blackra1n.app", "/Applications/FakeCarrier.app", "/Applications/Icy.app",
    "/Applications/IntelliScreen.app", "/Applications/MxTube.app", "/Applications/RockApp.app",
    "/Applications/SBSettings.app", "/Applications/WinterBoard.app",
    "/Library/MobileSubstrate/MobileSubstrate.dylib", "/Library/MobileSubstrate/DynamicLibraries",
    "/usr/lib/libsubstrate.dylib", "/usr/lib/TweakInject", "/usr/lib/libhooker.dylib",
    "/usr/lib/libsubstitute.dylib", "/usr/lib/libjailbreak.dylib", "/usr/lib/libcycript.dylib",
    "/bin/bash", "/usr/sbin/sshd", "/usr/bin/sshd", "/usr/libexec/sftp-server",
    "/usr/libexec/ssh-keysign", "/usr/libexec/cydia/firmware.sh",
    "/usr/sbin/frida-server", "/usr/bin/frida-server", "/usr/bin/cycript", "/usr/local/bin/cycript",
    "/etc/apt", "/private/etc/apt", "/private/var/lib/apt", "/private/var/lib/cydia",
    "/private/var/lib/dpkg", "/private/var/cache/apt", "/private/var/stash",
    "/private/var/tmp/cydia.log", "/var/log/apt",
    "/var/jb", "/var/binpack", "/var/lib/undecimus", "/usr/share/jailbreak",
    "/jb", "/.installed_unc0ver", "/.bootstrapped_electra", "/.cydia_no_stash",
  ]

  /// System folders a jailbreak moves to make room and replaces with a link.
  private static let linkedPaths = ["/Applications", "/Library/Ringtones", "/var/lib/undecimus/apt"]

  /// Parts of the names of libraries that tweak and instrumentation tools
  /// load into an app. Lower case; kept specific so no system library matches.
  private static let injectedLibraries = [
    "fridagadget", "frida", "cynject", "libcycript", "cycript", "mobilesubstrate",
    "cydiasubstrate", "substrateloader", "substrateinserter", "substratebootstrap",
    "tweakinject", "libhooker", "libsubstitute", "substitute-inserter", "substitute-loader",
    "ellekit", "sslkillswitch", "libjailbreak", "systemhook.dylib", "shadow.dylib", "/var/jb/",
  ]

  /// frida-server and Frida Gadget listen here unless told otherwise.
  private static let fridaPort: UInt16 = 27042

  // MARK: Check

  /// True when the app must stop. Only release builds stop: debug and
  /// profile builds run on simulators and on test phones with a debugger.
  static func mustBlock(_ result: [String: Any]) -> Bool {
    #if DEBUG || PROFILE
      return false
    #else
      return result["rooted"] as? Bool == true
        || result["hooked"] as? Bool == true
        || result["debuggerAttached"] as? Bool == true
        || result["signatureValid"] as? Bool != true
    #endif
  }

  /// Runs every check. Call on the main thread (it asks UIKit about URL
  /// schemes); the method channel and the activation observer both do.
  static func check() -> [String: Any] {
    var reasons: [String] = []

    #if targetEnvironment(simulator)
      // The simulator runs on the Mac's own file system, which has bash,
      // sshd and no sandbox walls: the jailbreak checks do not apply, and a
      // simulator alone is not a reason to block (same as an Android emulator).
      let simulator = true
      let jailbroken = false
    #else
      let simulator = false
      let jailbreak = jailbreakReasons()
      reasons += jailbreak
      let jailbroken = !jailbreak.isEmpty
    #endif
    if simulator { reasons.append("simulator") }

    let hooks = hookReasons(simulator: simulator)
    reasons += hooks
    let debugger = debuggerAttached()
    if debugger { reasons.append("debugger attached") }

    let (signature, signatureReasons) = signatureCheck(simulator: simulator)
    reasons += signatureReasons

    #if DEBUG
      let debuggable = true
    #else
      let debuggable = false
    #endif

    return [
      "rooted": jailbroken,
      "emulator": simulator,
      "debuggerAttached": debugger,
      "hooked": !hooks.isEmpty,
      "debuggable": debuggable,
      "signatureValid": signature.map { $0 as Any } ?? NSNull(),
      "reasons": reasons,
    ]
  }

  /// Release builds refuse a debugger from launch on. Looked up at run time
  /// because ptrace is not in the public iOS headers.
  static func denyDebuggerAttach() {
    #if !DEBUG && !PROFILE && !targetEnvironment(simulator)
      typealias PtraceFn = @convention(c) (CInt, pid_t, UnsafeMutableRawPointer?, CInt) -> CInt
      guard let handle = dlopen(nil, RTLD_NOW), let sym = dlsym(handle, "ptrace") else { return }
      let ptrace = unsafeBitCast(sym, to: PtraceFn.self)
      _ = ptrace(31 /* PT_DENY_ATTACH */, 0, nil, 0)
    #endif
  }

  // MARK: Jailbreak

  private static func exists(_ path: String) -> Bool {
    var info = stat()
    return lstat(path, &info) == 0
  }

  private static func jailbreakReasons() -> [String] {
    var out: [String] = []
    if jailbreakPaths.contains(where: exists) { out.append("jailbreak files") }

    let linked = linkedPaths.contains { path in
      var info = stat()
      return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFLNK
    }
    if linked { out.append("relocated system folder") }

    // The sandbox does not let an app create a file outside its container.
    let probe = "/private/jailbreak_test"
    let fd = open(probe, O_CREAT | O_WRONLY | O_TRUNC, 0o600)
    if fd >= 0 {
      close(fd)
      unlink(probe)
      out.append("sandbox not enforced (write)")
    }

    // Nor may it start a child process.
    if forkSucceeds() { out.append("sandbox not enforced (fork)") }

    // Package managers and file managers that exist only on a jailbreak.
    if Thread.isMainThread {
      let schemes = ["cydia://", "sileo://", "zbra://", "filza://"]
      if schemes.contains(where: { URL(string: $0).map(UIApplication.shared.canOpenURL) ?? false }) {
        out.append("jailbreak app installed")
      }
    }
    return out
  }

  /// fork() is marked unavailable in Swift, so it is looked up at run time.
  /// In the sandbox it fails; if it works, the child leaves at once.
  private static func forkSucceeds() -> Bool {
    typealias ForkFn = @convention(c) () -> pid_t
    guard let handle = dlopen(nil, RTLD_NOW), let sym = dlsym(handle, "fork") else { return false }
    let fork = unsafeBitCast(sym, to: ForkFn.self)
    let pid = fork()
    if pid == 0 { _exit(0) }
    if pid > 0 {
      var status: Int32 = 0
      waitpid(pid, &status, 0)
      return true
    }
    return false
  }

  // MARK: Hooking

  private static func hookReasons(simulator: Bool) -> [String] {
    var out: [String] = []
    // Xcode inserts its own diagnostics libraries on the simulator.
    if !simulator, let inserted = getenv("DYLD_INSERT_LIBRARIES"), strlen(inserted) > 0 {
      out.append("injected library")
    }
    for index in 0..<_dyld_image_count() {
      guard let raw = _dyld_get_image_name(index) else { continue }
      let name = String(cString: raw).lowercased()
      if let match = injectedLibraries.first(where: { name.contains($0) }) {
        out.append(match.contains("frida") ? "frida" : "hooking library")
        break
      }
    }
    if !out.contains("frida") && fridaListening() { out.append("frida") }
    return out
  }

  private static func fridaListening() -> Bool {
    let sock = socket(AF_INET, SOCK_STREAM, 0)
    guard sock >= 0 else { return false }
    defer { close(sock) }
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = fridaPort.bigEndian
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    let result = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    return result == 0
  }

  // MARK: Debugger

  private static func debuggerAttached() -> Bool {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
    guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0 else { return false }
    return (info.kp_proc.p_flag & P_TRACED) != 0
  }

  // MARK: Tampering

  /// True when this is our app as we built and signed it, false when it was
  /// re-signed, decrypted or edited. nil only in debug builds, which are
  /// signed by each developer. A release build on a device always answers
  /// true or false, so "could not tell" cannot open the app (fail closed).
  private static func signatureCheck(simulator: Bool) -> (Bool?, [String]) {
    #if DEBUG
      return (nil, [])
    #else
      var reasons = infoPlistReasons()
      if simulator {
        // Simulator builds are signed ad hoc, with no team and no encryption.
        return (reasons.isEmpty, reasons)
      }

      // Development and ad hoc installs carry their provisioning profile.
      // Apple removes it from App Store and TestFlight installs.
      if let team = provisioningTeam() {
        if team != expectedTeamId {
          reasons.append("provisioning team mismatch (re-signed app)")
        }
      } else {
        // Store installs are encrypted by FairPlay. A decrypted (dumped) copy
        // has cryptid 0, and one we cannot read is treated the same way.
        if encryptionCryptId() != 1 {
          reasons.append("app binary decrypted (dumped app)")
        }
      }

      // Every keychain item the app saves lands in a group that starts with
      // the signer's team, so a copy re-signed by anyone else cannot show
      // ours. nil (keychain locked) is not a failure on its own: the profile
      // or encryption check above still answers.
      if let team = keychainTeam(), team != expectedTeamId {
        reasons.append("signing team mismatch (re-signed app)")
      }
      return (reasons.isEmpty, reasons)
    #endif
  }

  /// The Info.plist values the app's security depends on, compared with
  /// the values compiled into this binary. Info.plist is also sealed by the
  /// code signature, so changing it means re-signing, which the team checks
  /// catch; this catches an edit on a device that skips signature checks.
  private static func infoPlistReasons() -> [String] {
    let info = Bundle.main.infoDictionary ?? [:]
    var out: [String] = []
    if Bundle.main.bundleIdentifier != expectedBundleId {
      out.append("bundle id changed (repackaged app)")
    }
    let schemes = Set(info["LSApplicationQueriesSchemes"] as? [String] ?? [])
    let modes = Set(info["UIBackgroundModes"] as? [String] ?? [])
    let changed =
      info["CFBundleExecutable"] as? String != expectedExecutable
      || info["CFBundleDisplayName"] as? String != expectedDisplayName
      || schemes != expectedQuerySchemes
      || modes != expectedBackgroundModes
      || forbiddenInfoKeys.contains { info[$0] != nil }
    if changed { out.append("Info.plist changed") }
    return out
  }

  private static func provisioningTeam() -> String? {
    guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
      let data = try? Data(contentsOf: url),
      let start = data.range(of: Data("<?xml".utf8)),
      let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
      let plist = try? PropertyListSerialization.propertyList(
        from: data.subdata(in: start.lowerBound..<end.upperBound), options: [], format: nil)
        as? [String: Any]
    else { return nil }
    // A profile we cannot read is not ours.
    return (plist["TeamIdentifier"] as? [String])?.first ?? ""
  }

  /// cryptid of the main executable's LC_ENCRYPTION_INFO_64 load command,
  /// or nil when there is none.
  private static func encryptionCryptId() -> UInt32? {
    for index in 0..<_dyld_image_count() {
      guard let header = _dyld_get_image_header(index), header.pointee.filetype == UInt32(MH_EXECUTE),
        header.pointee.magic == MH_MAGIC_64
      else { continue }
      var cursor = UnsafeRawPointer(header).advanced(by: MemoryLayout<mach_header_64>.size)
      for _ in 0..<header.pointee.ncmds {
        let command = cursor.load(as: load_command.self)
        if command.cmd == UInt32(LC_ENCRYPTION_INFO_64) {
          return cursor.load(as: encryption_info_command_64.self).cryptid
        }
        cursor = cursor.advanced(by: Int(command.cmdsize))
      }
      return nil
    }
    return nil
  }

  private static func keychainTeam() -> String? {
    let item: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "lo.integrity",
      kSecAttrAccount as String: "probe",
    ]
    var found: CFTypeRef?
    var lookup = item
    lookup[kSecReturnAttributes as String] = true
    lookup[kSecMatchLimit as String] = kSecMatchLimitOne
    var status = SecItemCopyMatching(lookup as CFDictionary, &found)
    if status == errSecItemNotFound {
      var add = item
      add[kSecValueData as String] = Data()
      add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      add[kSecReturnAttributes as String] = true
      status = SecItemAdd(add as CFDictionary, &found)
    }
    guard status == errSecSuccess,
      let attributes = found as? [String: Any],
      let group = attributes[kSecAttrAccessGroup as String] as? String,
      let team = group.split(separator: ".").first
    else { return nil }
    return String(team)
  }
}

/// Covers the app with a screen that cannot be dismissed when a release
/// build finds a jailbroken, hooked, debugged or modified copy (CIRA audit).
/// The iOS twin of the dialog in MainActivity.kt.
enum IntegrityBlocker {
  private static var window: UIWindow?

  /// Runs the checks and blocks if needed. Called on every activation, since
  /// Frida or a debugger can be attached after launch.
  static func enforce() {
    let result = DeviceIntegrity.check()
    guard DeviceIntegrity.mustBlock(result), window == nil else { return }
    let scene = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
      ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    guard let scene else { return }
    let tampered = result["signatureValid"] as? Bool != true
    let blocker = UIWindow(windowScene: scene)
    blocker.windowLevel = .alert + 1
    blocker.rootViewController = IntegrityBlockViewController(tampered: tampered)
    blocker.makeKeyAndVisible()
    window = blocker
  }
}

final class IntegrityBlockViewController: UIViewController {
  private let tampered: Bool

  init(tampered: Bool) {
    self.tampered = tampered
    super.init(nibName: nil, bundle: nil)
    isModalInPresentation = true
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground

    let icon = UIImageView(image: UIImage(systemName: "exclamationmark.shield"))
    icon.tintColor = .systemRed
    icon.preferredSymbolConfiguration = .init(pointSize: 48)
    icon.contentMode = .left

    let title = UILabel()
    title.text = "App blocked"
    title.font = .preferredFont(forTextStyle: .title2)
    title.adjustsFontForContentSizeCategory = true

    let message = UILabel()
    message.numberOfLines = 0
    message.font = .preferredFont(forTextStyle: .body)
    message.adjustsFontForContentSizeCategory = true
    message.text = tampered
      ? "This copy of the app has been modified and is not the official Aero India LO app. "
        + "Uninstall it and install the app from the official source."
      : "This device is jailbroken or running tools that can read or change app data. "
        + "For security, the Aero India LO app cannot be used on it."

    var config = UIButton.Configuration.filled()
    config.title = "Close app"
    let close = UIButton(configuration: config, primaryAction: UIAction { _ in
      // A security stop: the app has nothing left to do on this device.
      exit(0)
    })

    let stack = UIStackView(arrangedSubviews: [icon, title, message, close])
    stack.axis = .vertical
    stack.alignment = .fill
    stack.spacing = 16
    stack.setCustomSpacing(28, after: message)
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor, constant: 8),
      stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor, constant: -8),
      stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
    ])
  }
}
