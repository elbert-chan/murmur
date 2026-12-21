import Foundation
import AppKit

// CLI test hooks run before any UI is created.
if CommandLine.arguments.contains("--self-test") {
    SelfTestRunner.runAndExit()
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let appDelegate = AppDelegate()
    application.delegate = appDelegate
    application.run()
}
