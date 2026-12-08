import Foundation

enum FixtureLoader {
    static func loadData(_ filename: String) throws -> Data {
        if let url = Bundle.module.url(forResource: filename, withExtension: nil, subdirectory: "SyntheticFixtures") {
            return try Data(contentsOf: url)
        }
        if let url = Bundle.module.url(forResource: filename, withExtension: nil) {
            return try Data(contentsOf: url)
        }
        let fallback = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("SyntheticFixtures")
            .appendingPathComponent(filename)
        return try Data(contentsOf: fallback)
    }
}
