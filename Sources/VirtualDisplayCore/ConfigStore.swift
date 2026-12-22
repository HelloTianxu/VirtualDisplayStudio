import Foundation

public final class ConfigStore: @unchecked Sendable {
    public static let shared = ConfigStore()

    public static let launchAgentLabel = "com.local.virtualdisplaystudio"
    public static let appBundlePath = "/Applications/VirtualDisplayStudio.app"

    public let supportDirectory: URL
    public let configURL: URL
    public let socketPath: String
    public let launchAgentURL: URL

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.supportDirectory = appSupport.appendingPathComponent("VirtualDisplayStudio", isDirectory: true)
        self.configURL = supportDirectory.appendingPathComponent("config.json")
        self.socketPath = supportDirectory.appendingPathComponent("control.sock").path
        self.launchAgentURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(Self.launchAgentLabel).plist")

        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
    }

    public func load() -> AppConfiguration {
        guard let data = try? Data(contentsOf: configURL),
              let decoded = try? JSONDecoder().decode(AppConfiguration.self, from: data),
              !decoded.profiles.isEmpty else {
            let def = AppConfiguration.defaultConfig()
            save(def)
            return def
        }
        return decoded
    }

    public func save(_ config: AppConfiguration) {
        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    // MARK: - LaunchAgent Management

    public var isLaunchAtLoginEnabled: Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    @discardableResult
    public func setLaunchAtLogin(_ enabled: Bool, executablePath: String? = nil) -> Bool {
        if enabled {
            let binPath = executablePath ?? resolvedAppExecutablePath()
            let plist: [String: Any] = [
                "Label": Self.launchAgentLabel,
                "ProgramArguments": [binPath],
                "RunAtLoad": true,
                "KeepAlive": ["SuccessfulExit": false],
                "ProcessType": "Interactive",
                "StandardOutPath": supportDirectory.appendingPathComponent("studio.out.log").path,
                "StandardErrorPath": supportDirectory.appendingPathComponent("studio.err.log").path
            ]
            do {
                let dir = launchAgentURL.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try data.write(to: launchAgentURL, options: .atomic)
                return true
            } catch {
                return false
            }
        } else {
            if FileManager.default.fileExists(atPath: launchAgentURL.path) {
                try? FileManager.default.removeItem(at: launchAgentURL)
            }
            return true
        }
    }

    private func resolvedAppExecutablePath() -> String {
        let installed = "\(Self.appBundlePath)/Contents/MacOS/VirtualDisplayStudio"
        if FileManager.default.isExecutableFile(atPath: installed) {
            return installed
        }
        return Bundle.main.executablePath ?? installed
    }
}
