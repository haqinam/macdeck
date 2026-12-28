import ImageIO
import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// The Mac's folders. Files open here, and photos and files can be sent there.
struct FilesView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Place] = []

    struct Place: Hashable {
        let name: String
        /// Nil for the home folder.
        let path: String?
    }

    var body: some View {
        NavigationStack(path: $path) {
            FolderView(place: Place(name: "Home", path: nil), close: { dismiss() })
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                }
                .navigationDestination(for: Place.self) { FolderView(place: $0, close: { dismiss() }) }
        }
        // Copies of the Mac's files don't stay on this device.
        .onDisappear { try? FileManager.default.removeItem(at: MacRemote.downloads) }
    }
}

private struct FolderView: View {
    typealias File = MacRemote.File

    @Environment(MacSession.self) private var session
    @AppStorage("filesNewestFirst") private var newestFirst = false
    @State private var folder: MacRemote.Folder?
    @State private var problem: String?
    @State private var alert: String?
    @State private var search = ""
    @State private var transfer: Transfer?
    @State private var preview: URL?
    @State private var photos: [PhotosPickerItem] = []
    @State private var picksPhotos = false
    @State private var picksFiles = false
    @State private var sent: [String] = []
    let place: FilesView.Place
    let close: () -> Void

    struct Transfer {
        var title: String
        var progress: Progress?
        let task: Task<Void, Never>
    }

    private var files: [File] {
        var files = folder?.entries ?? []
        if !search.isEmpty { files = files.filter { $0.name.localizedCaseInsensitiveContains(search) } }
        return newestFirst ? files.sorted { $0.modifiedAt > $1.modifiedAt } : files
    }

    var body: some View {
        List {
            ForEach(files) { file in
                if file.isDirectory {
                    NavigationLink(value: FilesView.Place(name: file.name, path: file.path)) { FileRow(file: file) }
                        .contextMenu { actions(for: file) }
                } else {
                    Button { open(file) } label: { FileRow(file: file) }
                        .buttonStyle(.plain)
                        .contextMenu { actions(for: file) }
                }
            }
        }
        // Leaving the folder would stop the transfer. Cancel is the way to do that on purpose.
        .disabled(transfer != nil)
        .navigationBarBackButtonHidden(transfer != nil)
        .interactiveDismissDisabled(transfer != nil)
        .overlay { placeholder }
        .safeAreaInset(edge: .bottom) { banner }
        .animation(.smooth(duration: 0.3), value: transfer == nil)
        .animation(.smooth(duration: 0.3), value: sent)
        .searchable(text: $search, prompt: "Search this folder")
        .refreshable { await load() }
        .navigationTitle(place.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu("Send to Mac", systemImage: "square.and.arrow.up") {
                    Button("Photos", systemImage: "photo.on.rectangle") { picksPhotos = true }
                    Button("Files", systemImage: "folder") { picksFiles = true }
                }
                .disabled(folder == nil || transfer != nil)
                Menu("More", systemImage: "ellipsis") {
                    Picker("Sort by", selection: $newestFirst) {
                        Text("Name").tag(false)
                        Text("Newest First").tag(true)
                    }
                    NavigationLink(value: FilesView.Place(name: "Drives", path: "/Volumes")) {
                        Label("Drives", systemImage: "externaldrive")
                    }
                }
            }
        }
        .photosPicker(isPresented: $picksPhotos, selection: $photos, maxSelectionCount: 20, matching: .images, preferredItemEncoding: .compatible)
        .fileImporter(isPresented: $picksFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result, !urls.isEmpty { sendFiles(urls) }
        }
        .onChange(of: photos) { _, picked in
            guard !picked.isEmpty else { return }
            photos = []
            sendPhotos(picked)
        }
        .quickLookPreview($preview)
        .alert(alert ?? "", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {}
        .task { if folder == nil { await load() } }
        .onDisappear { transfer?.task.cancel() }
    }

    @ViewBuilder private var placeholder: some View {
        if let folder {
            if let reason = folder.problem {
                ContentUnavailableView("Can't Open This Folder", systemImage: "lock", description: Text(reason))
            } else if files.isEmpty, !search.isEmpty {
                ContentUnavailableView.search(text: search)
            } else if files.isEmpty {
                ContentUnavailableView("Nothing Here", systemImage: "folder",
                                       description: Text("If you expected files, your Mac may not let MacDeck see this folder."))
            }
        } else if let problem {
            ContentUnavailableView {
                Label("Can't Open This Folder", systemImage: "wifi.exclamationmark")
            } description: {
                Text(problem)
            } actions: {
                Button("Try Again") { Task { await load() } }.buttonStyle(.glass)
            }
        } else {
            ProgressView()
        }
    }

    /// A transfer that is under way, or what to do with what just arrived on the Mac.
    @ViewBuilder private var banner: some View {
        if let transfer {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(transfer.title).font(.subheadline).lineLimit(1)
                    if let progress = transfer.progress {
                        ProgressView(progress).labelsHidden()
                    } else {
                        ProgressView(value: 0)
                    }
                }
                Button("Cancel", systemImage: "xmark") { transfer.task.cancel() }
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
            }
            .bannerGlass()
        } else if !sent.isEmpty {
            HStack(spacing: 14) {
                Text(sent.count == 1 ? "Sent to your Mac" : "\(sent.count) files sent to your Mac").font(.subheadline)
                Spacer(minLength: 0)
                Button(sent.count == 1 ? "Type Path" : "Type Paths") { type(sent) }
                    .buttonStyle(.glassProminent)
                    .foregroundStyle(.black)
                Button("Dismiss", systemImage: "xmark") { sent = [] }
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
            }
            .bannerGlass()
        }
    }

    @ViewBuilder private func actions(for file: File) -> some View {
        if MacRemote.typedPath(file.path) != nil {
            Button("Type Path on Mac", systemImage: "keyboard") { type([file.path]) }
        }
        Button("Copy Path", systemImage: "doc.on.doc") { UIPasteboard.general.string = file.path }
        Button("Show in Finder", systemImage: "macwindow") {
            Task {
                do {
                    guard let remote = session.remote else { throw MacRemote.Failure.unreachable }
                    try await remote.showInFinder(file.path)
                    close()
                } catch { report(error) }
            }
        }
    }

    /// Closes the sheet, so it's plain to see where the text went.
    private func type(_ paths: [String]) {
        paths.forEach(session.typePath)
        close()
    }

    private func load() async {
        do {
            guard let remote = session.remote else { throw MacRemote.Failure.unreachable }
            folder = try await remote.folder(at: place.path)
            problem = nil
        } catch is CancellationError {
        } catch {
            // Keep showing what was there, rather than nothing.
            if folder == nil { problem = error.localizedDescription } else { alert = error.localizedDescription }
        }
    }

    private func report(_ error: Error) {
        if !(error is CancellationError) { alert = error.localizedDescription }
    }

    private func open(_ file: File) {
        start("Opening \(file.name)") { remote in
            preview = try await remote.download(file) { transfer?.progress = $0 }
        }
    }

    private func start(_ title: String, _ work: @escaping @MainActor (MacRemote) async throws -> Void) {
        guard transfer == nil else { return }
        sent = []
        transfer = Transfer(title: title, task: Task { @MainActor in
            do {
                guard let remote = session.remote else { throw MacRemote.Failure.unreachable }
                try await work(remote)
            } catch { report(error) }
            transfer = nil
        })
    }

    private func sendFiles(_ urls: [URL]) {
        send(urls.count) { index in
            let url = urls[index]
            return Outgoing(url: url, name: url.lastPathComponent, isPicked: true)
        }
    }

    private func sendPhotos(_ items: [PhotosPickerItem]) {
        let stamp = Date.now.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) at \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits)",
            timeZone: .current, calendar: .current
        ))
        send(items.count) { index in
            guard let data = try await items[index].loadTransferable(type: Data.self) else {
                throw MacRemote.Failure.refused("That photo couldn't be read.")
            }
            let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try data.write(to: url)
            return Outgoing(url: url, name: "Photo \(stamp).\(Self.ending(of: data))", isPicked: false)
        }
    }

    private struct Outgoing {
        let url: URL
        let name: String
        /// Whether it's someone else's file, which needs permission to read, rather than a copy to clean up.
        let isPicked: Bool
    }

    private func send(_ count: Int, _ outgoing: @escaping @MainActor (Int) async throws -> Outgoing) {
        guard let target = folder?.path else { return }
        start("Sending to your Mac") { remote in
            var arrived: [String] = []
            defer { sent = arrived }
            for index in 0..<count {
                let file = try await outgoing(index)
                try Task.checkCancellation()
                let isOpen = file.isPicked && file.url.startAccessingSecurityScopedResource()
                defer {
                    if isOpen { file.url.stopAccessingSecurityScopedResource() }
                    if !file.isPicked { try? FileManager.default.removeItem(at: file.url) }
                }
                transfer?.title = count == 1 ? "Sending \(file.name)" : "Sending \(index + 1) of \(count)"
                arrived.append(try await remote.upload(file.url, named: file.name, to: target) { transfer?.progress = $0 })
            }
            await load()
        }
    }

    /// Photos arrive converted, so the picker's own type may not be what the data is.
    private static func ending(of data: Data) -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let type = CGImageSourceGetType(source) else { return "jpg" }
        return UTType(type as String)?.preferredFilenameExtension ?? "jpg"
    }
}

private extension View {
    func bannerGlass() -> some View {
        padding(.horizontal, 18)
            .padding(.vertical, 10)
            .frame(maxWidth: 480)
            .smokedGlass(in: .rect(cornerRadius: 26))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

private struct FileRow: View {
    let file: MacRemote.File

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(file.isDirectory ? .primary : .secondary)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name).lineLimit(2)
                if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var detail: String? {
        let date = (try? Date(file.modifiedAt, strategy: .iso8601))?.formatted(.relative(presentation: .named))
        if file.isDirectory { return date }
        return [file.size.formatted(.byteCount(style: .file)), date].compactMap(\.self).joined(separator: ", ")
    }

    private var symbol: String {
        if file.isDirectory { return file.name.hasSuffix(".app") ? "app.fill" : "folder.fill" }
        guard let type = UTType(filenameExtension: (file.name as NSString).pathExtension) else { return "doc" }
        if type.conforms(to: .image) { return "photo" }
        if type.conforms(to: .audiovisualContent) { return "film" }
        if type.conforms(to: .archive) { return "archivebox" }
        if type.conforms(to: .text) || type.conforms(to: .pdf) { return "doc.text" }
        return "doc"
    }
}
