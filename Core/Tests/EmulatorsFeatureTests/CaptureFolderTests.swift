import AVFoundation
import Testing
import TestSupport
@testable import EmulatorsFeature

/// A real one of 2 seconds.
func writeMovie(to file: URL) async throws {
    let writer = try AVAssetWriter(outputURL: file, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64])
    let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input)
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    for second in 0..<2 {
        var frame: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &frame)
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
        try #require(frames.append(#require(frame), withPresentationTime: CMTime(value: CMTimeValue(second), timescale: 1)))
    }
    input.markAsFinished()
    await writer.finishWriting()
}

@Suite final class CaptureFolderTests {
    private let documents: URL
    private let trash: URL
    private let folder: CaptureFolder
    private let lisbon = TimeZone(identifier: "Europe/Lisbon")!
    /// 21:41:07 in Lisbon.
    private let moment = at("2026-12-25T21:41:07Z")

    init() throws {
        let documents = try temporaryFolder()
        let trash = try temporaryFolder()
        self.documents = documents
        self.trash = trash
        // Like the Trash, it takes two files with the same name.
        folder = CaptureFolder(url: documents.appending(path: "Tug")) { try FileManager.default.moveItem(at: $0, to: trash.appending(path: UUID().uuidString)) }
    }

    deinit {
        for url in [documents, folder.url] { allow(0o700, url) }
        for url in [documents, trash] { try? FileManager.default.removeItem(at: url) }
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    private func allow(_ rights: Int, _ url: URL) { try? FileManager.default.setAttributes([.posixPermissions: rights], ofItemAtPath: url.path) }

    /// A file of the person in the folder.
    private func put(_ name: String, madeAt date: Date = at("2026-12-25T10:00:00Z")) throws {
        let file = folder.url.appending(path: name)
        try write("content", to: file)
        try FileManager.default.setAttributes([.creationDate: date], ofItemAtPath: file.path)
    }

    /// A tool that was killed leaves the start of one.
    @Test func onlyAWholeVideoPlays() async throws {
        let movie = documents.appending(path: "movie.mov")
        try await writeMovie(to: movie)
        #expect(await Capture.plays(movie))
        let bytes = try Data(contentsOf: movie)
        for part in [bytes.prefix(bytes.count / 2), Data()] {
            try part.write(to: movie)
            #expect(await !Capture.plays(movie))
        }
        #expect(await !Capture.plays(documents.appending(path: "none.mov")))
    }

    // MARK: The folder

    /// The captures from before are there.
    @Test func itsPlaceStays() { #expect(CaptureFolder.usual.path == URL.documentsDirectory.path + "/Tug") }

    @Test func lookingMakesNoFolder() async throws {
        #expect(try await folder.captures() == nil)
        #expect(!exists(folder.url))
    }

    @Test func aFolderFromBeforeKeepsItsFiles() async throws {
        try put("mine.png")
        try await folder.prepare()
        try await folder.prepare()
        #expect(try await folder.captures()?.map(\.name) == ["mine"])
    }

    @Test func withoutAccessItSaysSo() async throws {
        allow(0o500, documents)
        await #expect(throws: FolderError.noAccess) { try await self.folder.prepare() }
        allow(0o700, documents)
        try await folder.prepare()

        // It has to be able to save there, too.
        allow(0o500, folder.url)
        await #expect(throws: FolderError.noAccess) { try await self.folder.prepare() }
        allow(0o000, folder.url)
        await #expect(throws: FolderError.noAccess) { try await self.folder.captures() }
    }

    @Test func aFileWithItsNameSaysWhy() async throws {
        try write("not a folder", to: folder.url)
        await #expect {
            try await self.folder.prepare()
        } throws: { error in
            if case .failed(let words) = error as? FolderError { !words.isEmpty } else { false }
        }
        #expect(try String(contentsOf: folder.url, encoding: .utf8) == "not a folder")
    }

    @Test func onlyPicturesAndVideosAreListed() async throws {
        for (hour, name) in ["a.png", "b.JPG", "c.mov", "d.mp4", "e.txt", ".f.png"].enumerated() {
            try put(name, madeAt: at("2026-12-25T1\(hour):00:00Z"))
        }
        try write("in a folder", to: folder.url.appending(path: "more.png/g.png"))
        let captures = try #require(try await folder.captures())
        #expect(captures.map(\.name) == ["d", "c", "b", "a"])
        #expect(captures.map(\.kind) == [.video, .video, .screenshot, .screenshot])
        #expect(captures.first?.madeAt == at("2026-12-25T13:00:00Z"))
    }

    // MARK: Files

    @Test func noFileIsEverReplaced() async throws {
        try await folder.prepare()
        let name = Capture.name(of: .mediumPhone, at: moment, in: lisbon)
        for text in ["first", "second", "third"] { _ = try await folder.save(Data(text.utf8), named: name, madeAt: moment) }
        let captures = try #require(try await folder.captures())
        #expect(captures.map(\.name) == ["\(name) 3", "\(name) 2", name])
        #expect(try captures.map { try String(contentsOf: $0.url, encoding: .utf8) } == ["third", "second", "first"])

        let videos = [documents.appending(path: "one.mp4"), documents.appending(path: "two.mp4")]
        for video in videos { try write(video.lastPathComponent, to: video) }
        #expect(try await folder.take(videos[0], named: name, madeAt: moment).lastPathComponent == "\(name).mp4")
        #expect(try await folder.take(videos[1], named: name, madeAt: moment).lastPathComponent == "\(name) 2.mp4")
        #expect(try String(contentsOf: folder.url.appending(path: "\(name).mp4"), encoding: .utf8) == "one.mp4")
    }

    @Test func aVideoMovesInWithTheDateOfItsStart() async throws {
        try await folder.prepare()
        let video = documents.appending(path: "recording.mov")
        try write("a movie", to: video)
        let url = try await folder.take(video, named: "Phone", madeAt: moment)
        let capture = try #require(try await folder.captures()?.first)
        #expect(capture.url.lastPathComponent == url.lastPathComponent)
        #expect(capture.kind == .video)
        #expect(capture.madeAt == moment)
        #expect(!exists(video))
    }

    @Test func aVideoThatCantMoveStaysWhereItIs() async throws {
        try await folder.prepare()
        let video = documents.appending(path: "recording.mov")
        try write("a movie", to: video)
        allow(0o500, folder.url)
        await #expect(throws: FolderError.noAccess) { try await self.folder.take(video, named: "Phone", madeAt: self.moment) }
        #expect(exists(video))
    }

    @Test func whatIsInTheTrashIsNoLongerListed() async throws {
        try put("one.png")
        try put("two.png")
        let one = folder.url.appending(path: "one.png")
        try await folder.moveToTrash(one)
        #expect(try await folder.captures()?.map(\.name) == ["two"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: trash.path).count == 1)
        // It is gone already, as when the person deleted it in Finder.
        try await folder.moveToTrash(one)
    }

    // MARK: Names

    @Test func aNameLooksTheSameOnEveryMac() {
        #expect(Capture.name(of: .iPhone18Pro, at: moment, in: lisbon) == "iPhone 18 Pro (iOS 27.2) 2026-12-25 at 21.41.07")
        #expect(Capture.name(of: .mediumPhone, at: at("2026-01-02T03:04:05Z"), in: .gmt) == "Medium Phone (API 36) 2026-01-02 at 03.04.05")
    }

    @Test func strangeNamesOfDevices() {
        let strange = device("a/b: 2")
        let name = Capture.name(of: strange, at: moment, in: lisbon)
        #expect(name == "a-b- 2 (API 36) 2026-12-25 at 21.41.07")
        #expect(capture(name).isOf(strange))

        let long = device(String(repeating: "long ", count: 60))
        let longName = Capture.name(of: long, at: moment, in: lisbon)
        #expect(longName.count == 100 + " 2026-12-25 at 21.41.07".count)
        #expect(capture(longName).isOf(long))
    }

    @Test func aCaptureKnowsItsDevice() {
        let name = Capture.name(of: .iPhone18Pro, at: moment, in: lisbon)
        let captures = [name, "\(name) login", "login", "iPhone 18 Pro Max (iOS 27.2) 2026-12-25 at 21.41.07", "iPhone 18 Pro (iOS 27.0) 2026-12-25 at 21.41.07"]
            .map(capture)
        #expect(captures.map { $0.isOf(.iPhone18Pro) } == [true, true, false, false, false])
        #expect(captures.map(\.source) == [
            "iPhone 18 Pro (iOS 27.2)", "iPhone 18 Pro (iOS 27.2)", nil, "iPhone 18 Pro Max (iOS 27.2)", "iPhone 18 Pro (iOS 27.0)",
        ])
    }

    @Test func daysAreThoseOfTheCalendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = lisbon
        let captures = [capture("late", at("2026-12-25T00:01:00Z")), capture("early", at("2026-12-24T23:59:00Z"))]
        let days = captures.byDay(calendar)
        #expect(days.map(\.day) == [at("2026-12-25T00:00:00Z"), at("2026-12-24T00:00:00Z")])
        #expect(days.map { $0.captures.map(\.name) } == [["late"], ["early"]])
    }

    private func device(_ name: String) -> Device {
        Device(id: .init(.android, "Phone"), name: name, system: "API 36", kind: .phone, hasTwoScreens: false, longestVideo: nil, power: .on)
    }

    private func capture(_ name: String) -> Capture { capture(name, moment) }
    private func capture(_ name: String, _ date: Date) -> Capture {
        Capture(url: URL(filePath: "/Tug/\(name).png"), kind: .screenshot, madeAt: date)
    }
}
