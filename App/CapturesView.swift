import AppKit
import AVFoundation
import DashboardCore
import NotesFeature
import SwiftUI

/// Screenshots and videos, the newest first, by day.
struct CapturesView: View {
    @Environment(EmulatorStore.self) private var emulators
    let title: String
    let captures: [Capture]
    /// Whether they are of more than one device.
    let showsDevices: Bool

    @State private var selected: Capture.ID?

    private let columns = [GridItem(.adaptive(minimum: 108, maximum: 108), spacing: 8, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                if !captures.isEmpty { Text(captures.count, format: .number).foregroundStyle(.secondary).monospacedDigit() }
                Spacer()
                Button { NSWorkspace.shared.open(emulators.folder) } label: { Image(systemName: "folder") }
                    .buttonStyle(.borderless)
                    .disabled(emulators.captures == nil)
                    .help("Show in Finder")
                    .accessibilityLabel("Show in Finder")
            }
            if let problem = emulators.capturesProblem {
                // Without this, its lines would make the window's content taller than the window.
                ScrollView { MessageView(message: problem).frame(maxWidth: .infinity, alignment: .leading) }
            } else if captures.isEmpty {
                Text("Nothing captured yet").foregroundStyle(.secondary)
            } else {
                grid
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var grid: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(captures.byDay()) { day in
                    DayTitle(day: day.day)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                        ForEach(day.captures) { capture in
                            CaptureTile(capture: capture, showsDevice: showsDevices, isSelected: selected == capture.id) { selected = capture.id }
                        }
                    }
                }
            }
        }
        // A click on a capture gives it the focus, and then it gets the Delete key.
        .focusable()
        .focusEffectDisabled()
        .onDeleteCommand {
            guard let capture = captures.first(where: { $0.id == selected }) else { return }
            Task { await emulators.moveToTrash(capture) }
        }
    }
}

private struct DayTitle: View {
    let day: Date

    var body: some View {
        // "Today" is wrong after midnight.
        TimelineView(.everyMinute) { _ in
            Text(title).font(.callout).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
        }
    }

    private var title: String {
        let calendar = Calendar.current
        return if calendar.isDateInToday(day) { "Today" } else if calendar.isDateInYesterday(day) { "Yesterday" } else {
            day.formatted(date: .abbreviated, time: .omitted)
        }
    }
}

/// One capture: a small picture and its time. A double-click opens it, and it can be dragged into another app.
private struct CaptureTile: View {
    @Environment(EmulatorStore.self) private var emulators
    @Environment(NoteStore.self) private var notes
    @Environment(\.openWindow) private var openWindow
    let capture: Capture
    let showsDevice: Bool
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            Thumbnail(url: capture.url, size: 96)
                .overlay(alignment: .bottom) { if capture.kind == .video { VideoLength(url: capture.url) } }
            if showsDevice {
                Text(name)
                    .font(.callout)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            Text(clockTime(capture.madeAt))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(6)
        .background(isSelected ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .onTapGesture(count: 2, perform: open)
        .simultaneousGesture(TapGesture().onEnded(select))
        .onDrag { NSItemProvider(object: capture.url as NSURL) }
        .contextMenu {
            Button("Open", action: open)
            Button("Copy", action: copyFile)
            Button("Make a Note", action: makeNote)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([capture.url]) }
            Divider()
            Button("Move to Trash", role: .destructive) { Task { await emulators.moveToTrash(capture) } }
        }
        .help(capture.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(capture.kind == .video ? "Video" : "Screenshot") of \(name), \(capture.madeAt.formatted(date: .abbreviated, time: .shortened))")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Open", open)
    }

    /// A file that the person renamed, or put there, says nothing about its device.
    private var name: String { capture.source ?? capture.name }

    private func open() { NSWorkspace.shared.open(capture.url) }

    private func copyFile() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([capture.pasteboardItem])
    }

    private func makeNote() {
        let note = notes.add(text: name)
        Task { await notes.addAttachments([capture.url], to: note.id) }
        openWindow(id: AppWindow.notes.rawValue)
    }
}

extension Capture {
    /// The file for Finder and mail, and the picture for a text field that takes pictures.
    var pasteboardItem: NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        if url.pathExtension.lowercased() == "png", let png = try? Data(contentsOf: url) { item.setData(png, forType: .png) }
        return item
    }
}

/// "0:42" on the picture of a video.
private struct VideoLength: View {
    let url: URL
    @State private var length: Duration?

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "play.fill").imageScale(.small)
            if let length { Text(length, format: .time(pattern: .minuteSecond)) }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.white)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(.black.opacity(0.65), in: .capsule)
        .padding(4)
        .task(id: url) {
            guard let time = try? await AVURLAsset(url: url).load(.duration), time.isNumeric else { return }
            length = .seconds(time.seconds)
        }
    }
}
