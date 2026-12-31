import ApplicationServices

/// The permission to control other apps' windows. macOS 27.3 renamed it and lets users allow single apps only.
enum Access {
    static var name: String {
        if #available(macOS 27.3, *) { "System & App Protection Override" } else { "Accessibility" }
    }

    /// Allowed for every app. From 27.3, `AXIsProcessTrusted` is already true with one app allowed.
    static var all: Bool {
        if #available(macOS 27.3, *) {
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications] as CFDictionary)
        } else {
            AXIsProcessTrusted()
        }
    }

    static func prompt() {
        var options: [CFString: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true]
        if #available(macOS 27.3, *) { options[kAXTrustedCheckOptionTargetBundleIdentifier] = kAXTrustedCheckTargetAllApplications }
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
}
