import AppKit
import BilgeCore

@main
struct BilgeMain {
    @MainActor
    static func main() {
        if let status = BilgeCLI.run(Array(CommandLine.arguments.dropFirst())) {
            exit(status)
        }
        let appDelegate = AppDelegate()
        let app = NSApplication.shared
        app.delegate = appDelegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
