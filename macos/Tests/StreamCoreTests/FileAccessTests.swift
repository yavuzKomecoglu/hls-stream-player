import XCTest
@testable import StreamCore

final class FileAccessTests: XCTestCase {
    func testBookmarkFindsAFileThatMoved() throws {
        let defaults = UserDefaults(suiteName: "FileAccessTests-\(UUID())")!
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.m3u"), moved = folder.appendingPathComponent("b.m3u")
        try Data("#EXTM3U".utf8).write(to: file)
        FileAccess.remember(file, defaults: defaults)
        try FileManager.default.moveItem(at: file, to: moved)
        XCTAssertEqual(try FileAccess.read(file, defaults: defaults), Data("#EXTM3U".utf8))
        FileAccess.forget(file, defaults: defaults)
        XCTAssertThrowsError(try FileAccess.read(file, defaults: defaults))
    }
}
