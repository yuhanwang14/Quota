import Foundation

enum SourceRootCheck {
    static func directoryExists(atPath path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    static func fileExists(atPath path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    static func isCustomDatabaseInstalled(path: String, expectedParentName: String) -> Bool {
        if fileExists(atPath: path) {
            return true
        }
        let parent = URL(fileURLWithPath: path).deletingLastPathComponent()
        return parent.lastPathComponent == expectedParentName && directoryExists(atPath: parent.path)
    }

    static func isAgyCustomDatabaseInstalled(path: String) -> Bool {
        if fileExists(atPath: path) {
            return true
        }
        let parent = URL(fileURLWithPath: path).deletingLastPathComponent()
        return parent.lastPathComponent == "antigravity-cli"
            && parent.deletingLastPathComponent().lastPathComponent == ".gemini"
            && directoryExists(atPath: parent.path)
    }
}
