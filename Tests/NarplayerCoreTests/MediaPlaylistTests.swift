import XCTest
@testable import NarplayerCore

final class MediaPlaylistTests:XCTestCase {
    var root:URL!,folder:URL!
    override func setUpWithError() throws {
        root=FileManager.default.temporaryDirectory.appendingPathComponent("narplayer-\(UUID().uuidString)",isDirectory:true)
        folder=root.appendingPathComponent("folder",isDirectory:true)
        try FileManager.default.createDirectory(at:folder.appendingPathComponent("inside"),withIntermediateDirectories:true)
        for name in ["10.jpg","2.jpg","song.mp3","notes.txt",".hidden.png","live.heic","live.mov","clip.mp4","inside/deep.jpg"] {
            try Data().write(to:folder.appendingPathComponent(name))
        }
        // A file in the folder above must not come either.
        try Data().write(to:root.appendingPathComponent("above.jpg"))
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at:root) }
    func names(_ items:[PlayItem])->[String] { items.map(\.url.lastPathComponent) }

    /// Only the media in the same folder, by name (2 before 10), starting at the opened file.
    func testOneFileOpensItsFolder() throws {
        let around=try XCTUnwrap(MediaPlaylist.folder(around:folder.appendingPathComponent("song.mp3")))
        XCTAssertEqual(names(around.items),["2.jpg","10.jpg","clip.mp4","live.heic","song.mp3"])
        XCTAssertEqual(around.start,4)
    }
    func testFilesThatOpenAlone() {
        XCTAssertNil(MediaPlaylist.folder(around:folder.appendingPathComponent("notes.txt")),"Not media.")
        XCTAssertNil(MediaPlaylist.folder(around:folder.appendingPathComponent(".hidden.png")),"Hidden.")
        XCTAssertNil(MediaPlaylist.folder(around:folder.appendingPathComponent("live.mov")),"The video half of a Live Photo.")
    }
    /// A full folder keeps the part around the opened file.
    func testFullFolderKeepsTheOpenedFile() throws {
        let around=try XCTUnwrap(MediaPlaylist.folder(around:folder.appendingPathComponent("song.mp3"),limit:2))
        XCTAssertEqual(names(around.items),["live.heic","song.mp3"])
        XCTAssertEqual(around.start,1)
    }
    /// A very large folder stops reading after twice the limit.
    func testLargeFolderScanIsCapped() throws {
        for i in 0..<20 { try Data().write(to:folder.appendingPathComponent("extra\(i).jpg")) }
        let items=MediaPlaylist.items(from:[folder],limit:3)
        XCTAssertLessThanOrEqual(items.count,3)
    }
}
