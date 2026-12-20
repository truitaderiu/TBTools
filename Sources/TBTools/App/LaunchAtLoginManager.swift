import Foundation

enum LaunchAtLoginManager {
    private static let label = "com.sage.tbtools"

    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) {
        let fm = FileManager.default
        if enabled {
            let executablePath = preferredExecutablePath()
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [executablePath, "--background"],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            do {
                try fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try data.write(to: plistURL, options: .atomic)
            } catch {
                NSLog("TBTools: error activant l'inici automàtic: \(error.localizedDescription)")
            }
        } else {
            if fm.fileExists(atPath: plistURL.path) {
                try? fm.removeItem(at: plistURL)
            }
        }
    }

    private static func preferredExecutablePath() -> String {
        let installedPath = "/Applications/TBTools.app/Contents/MacOS/TBTools"
        if FileManager.default.isExecutableFile(atPath: installedPath) {
            return installedPath
        }
        return Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments[0]
    }
}
