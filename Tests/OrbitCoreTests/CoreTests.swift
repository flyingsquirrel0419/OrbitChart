import Foundation
import XCTest
@testable import OrbitCore

final class CoreTests: XCTestCase {
    let resources=URL(fileURLWithPath:#filePath).deletingLastPathComponent()
    func temporary() throws -> URL {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("orbit-test-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        addTeardownBlock{try? FileManager.default.removeItem(at:root)}
        return root
    }
    func chart(_ angles:String="[0,0,0]", actions:String="[]", audio:String="a.wav") throws -> Chart {
        try Chart.parse(Data(#"{"settings":{"bpm":120,"offset":250,"song":"Some,] title","songFilename":"\#(audio)",},"angleData":\#(angles),"actions":\#(actions),}"#.utf8))
    }
    func testZippedDemoImportsAndCanCompleteEveryTap() throws {
        let root=try temporary()
        let url=resources.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("iOS/OrbitPulse.zip")
        let loaded=try MapImport.load(url,in:root)
        XCTAssertEqual(loaded.chart.title,"Orbit Pulse")
        XCTAssertEqual(loaded.chart.times.count,16)
        XCTAssertEqual(loaded.chart.tiles.count,16)
        XCTAssertEqual(String(data:try Data(contentsOf:loaded.audioURL).prefix(4),encoding:.ascii),"RIFF")
        var score=Score()
        for t in loaded.chart.times {XCTAssertTrue(score.tap(loaded.chart.times,t))}
        XCTAssertEqual(score.best,16);XCTAssertEqual(score.misses,0)
    }
    func testFolderChoosesMainAndResolvesCaseInsensitiveAudio() throws {
        let root=try temporary()
        let map=root.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at:map,withIntermediateDirectories:false)
        let c=Data(#"{"settings":{"bpm":120,"songFilename":"Audio.WAV"},"pathData":"RRR"}"#.utf8)
        try c.write(to:map.appendingPathComponent("main.adofai"))
        try c.write(to:map.appendingPathComponent("extra.adofai"))
        try Data("not an audio decoder test".utf8).write(to:map.appendingPathComponent("audio.wav"))
        let dst=try temporary()
        let x=try MapImport.load(root,in:dst)
        XCTAssertEqual(x.chart.times,[0,0.5,1])
        XCTAssertTrue(FileManager.default.fileExists(atPath:x.audioURL.path))
    }
    func testFolderDoesNotUseSymLinkedAudio() throws {
        let root=try temporary(), other=try temporary()
        let audio=other.appendingPathComponent("source.wav")
        try Data([0]).write(to:audio)
        try FileManager.default.createSymbolicLink(at:root.appendingPathComponent("a.wav"),withDestinationURL:audio)
        try Data(#"{"settings":{"bpm":120,"songFilename":"a.wav"},"pathData":"RRR"}"#.utf8).write(to:root.appendingPathComponent("main.adofai"))
        XCTAssertThrowsError(try MapImport.load(root,in:try temporary()))
    }
    func testUnsafeOrBrokenZIPAbortsWithoutSavedFiles() throws {
        let root=try temporary()
        for name in ["unsafe-path","symlink","bad-crc","not-vorbis"] {
            let url=resources.appendingPathComponent("Fixtures/\(name).zip")
            XCTAssertThrowsError(try MapImport.load(url,in:root),"\(name) must fail")
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath:root.path),[])
        }
    }
    func testVorbisBecomesPlayablePCMAndDropsSourceCopy() throws {
        let x=try MapImport.load(resources.appendingPathComponent("Fixtures/vorbis.zip"),in:try temporary())
        let bytes=try Data(contentsOf:x.audioURL)
        XCTAssertEqual(x.audioURL.pathExtension,"wav")
        XCTAssertEqual(String(data:bytes.prefix(4),encoding:.ascii),"RIFF")
        XCTAssertEqual(String(data:bytes[8..<12],encoding:.ascii),"WAVE")
        XCTAssertEqual(Int(bytes.u32(40)),bytes.count-44)
        XCTAssertEqual(bytes.u32(24),22050)
        XCTAssertEqual(bytes.u16(22),1)
        XCTAssertFalse(FileManager.default.fileExists(atPath:x.directory.appendingPathComponent("audio.ogg").path))
    }
    func testOffsetStraightTurnsAndTimingEventOrder() throws {
        let x=try chart("[0,90,0,0]",actions:#"[{"floor":1,"eventType":"Twirl"},{"floor":1,"eventType":"SetSpeed","speedType":"Multiplier","bpmMultiplier":2}]"#)
        XCTAssertEqual(x.times,[0.25,0.5,0.625,0.875])
        XCTAssertEqual(x.title,"Some,] title")
        XCTAssertEqual(x.tiles.last!.x,2,accuracy:1e-6)
        XCTAssertEqual(x.tiles.last!.y,-1,accuracy:1e-6)
    }
    func testMidspinAddsNoInput() throws {
        let x=try chart("[0,999,90]")
        XCTAssertEqual(x.times,[0.25,1.0]);XCTAssertEqual(x.tiles.count,2)
        XCTAssertThrowsError(try chart("[0,999,999,90]"))
    }
    func testAdvancedTimingUnsupportedRatherThanMisplayed() throws {
        XCTAssertThrowsError(try chart(actions:#"[{"floor":1,"eventType":"Hold"}]"#))
        XCTAssertThrowsError(try chart(audio:"../private.wav"))
        XCTAssertThrowsError(try chart("[0,90,0]",actions:#"[{"floor":99,"eventType":"Twirl"}]"#))
        let cosmetics=try chart(actions:#"[{"floor":1,"eventType":"MoveCamera"}]"#)
        XCTAssertEqual(cosmetics.ignoredEffects,["MoveCamera"])
    }
    func testFastNotesDoNotDoubleCountAndComboResets() throws {
        let times=[0.25,0.29,0.33,0.37];var score=Score()
        XCTAssertTrue(score.tap(times,0.25))
        XCTAssertFalse(score.tap(times,0.251))
        XCTAssertTrue(score.tap(times,0.33))
        XCTAssertEqual(score.hits,2);XCTAssertEqual(score.misses,1);XCTAssertEqual(score.combo,1)
        score.advance(times,0.50);XCTAssertEqual(score.index,4);XCTAssertEqual(score.misses,2)
    }
}
