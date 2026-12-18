import AppKit
import ApplicationServices

enum Permissions {
    /// Needed to read the pixels (and titles) of other apps' menu bar items.
    static var hasScreenRecording: Bool { CGPreflightScreenCaptureAccess() }
    /// Needed to post clicks / ⌘-drags to other apps' menu bar items.
    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    static func requestScreenRecording() {
        if !CGRequestScreenCaptureAccess() { openPane("Privacy_ScreenCapture") }
    }

    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if !AXIsProcessTrustedWithOptions([key: true] as CFDictionary) { openPane("Privacy_Accessibility") }
    }

    static func openPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct PermissionState: Equatable {
    var screenRecording = Permissions.hasScreenRecording
    var accessibility = Permissions.hasAccessibility
    var all: Bool { screenRecording && accessibility }
}
