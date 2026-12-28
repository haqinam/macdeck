import Foundation

/// The Mac's files, commands and saved lists. They go over HTTP, so a big file never holds up the picture.
struct MacRemote {
    let address: URL
    let token: String

    struct File: Decodable, Identifiable, Hashable {
        let name: String
        let path: String
        let isDirectory: Bool
        let size: Int64
        /// ISO 8601 in UTC, so it sorts as text.
        let modifiedAt: String
        var id: String { path }
    }

    struct Folder: Decodable, Equatable {
        let path: String
        let entries: [File]
        /// Why the Mac couldn't open it. Macs with an older MacDeck only say that it's empty.
        let problem: String?
    }

    struct Output: Decodable, Equatable {
        let exitCode: Int
        let stdout: String
        let stderr: String
    }

    enum Failure: LocalizedError, Equatable {
        case unreachable, paused, tooLarge, unsupported
        case refused(String)

        var errorDescription: String? {
            switch self {
            case .unreachable: "Your Mac didn't answer. If it's asking for permission on its screen, answer that and try again."
            case .paused: "MacDeck is paused on your Mac."
            case .tooLarge: "Files sent to your Mac can be up to 100 MB."
            case .unsupported: "Your Mac needs a newer MacDeck for this."
            case .refused(let reason): reason
            }
        }
    }

    /// What the Mac accepts in one upload.
    static let largestUpload = 100_000_000

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        // A command may take 20 seconds, and the first look into a folder waits for macOS to ask about it.
        configuration.timeoutIntervalForRequest = 60
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    // MARK: - Files

    /// No path means the home folder.
    func folder(at path: String?) async throws -> Folder {
        let query = path.map { [URLQueryItem(name: "path", value: $0)] } ?? []
        return try await decode(request("api/files", query))
    }

    /// Copies a file here, under its own name in a folder of its own.
    func download(_ file: File, watching: @escaping (Progress) -> Void) async throws -> URL {
        let request = request("api/files/download", [URLQueryItem(name: "path", value: file.path)])
        let (temporary, response) = try await reaching {
            try await Self.session.download(for: request, delegate: TransferWatcher(watching))
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let body = try? Data(contentsOf: temporary)
            try? FileManager.default.removeItem(at: temporary)
            throw Self.failure(response, body ?? Data())
        }
        let folder = Self.downloads.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: file.name)
        try FileManager.default.moveItem(at: temporary, to: copy)
        return copy
    }

    /// Sends a file into a folder on the Mac without replacing one that is there, and returns its path.
    func upload(_ file: URL, named name: String, to folder: String, watching: @escaping (Progress) -> Void) async throws -> String {
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= Self.largestUpload else { throw Failure.tooLarge }
        // The Mac doesn't list hidden files, so it can't be known whether this would replace one.
        guard !name.hasPrefix(".") else { throw Failure.refused("Files whose names start with a dot can't be sent.") }
        // Ask again, because the Mac replaces a file that has the same name.
        let target = try await self.folder(at: folder)
        // A folder that can't be read looks empty, and then nothing would keep a file from being replaced.
        if let problem = target.problem { throw Failure.refused(problem) }
        let taken = target.entries.map(\.name)
        var request = request("api/files/upload", [
            URLQueryItem(name: "dir", value: folder),
            URLQueryItem(name: "name", value: Self.freeName(for: name, among: taken))
        ])
        request.httpMethod = "POST"
        let upload = request
        let (data, response) = try await reaching {
            try await Self.session.upload(for: upload, fromFile: file, delegate: TransferWatcher(watching))
        }
        struct Answer: Decodable { let path: String }
        return try Self.read(Answer.self, from: data, response).path
    }

    func showInFinder(_ path: String) async throws {
        _ = try await send(request("api/files/reveal", json: ["path": path]))
    }

    static var downloads: URL { FileManager.default.temporaryDirectory.appending(path: "From Mac") }

    /// The Mac's disk ignores case, so "Photo.jpg" would replace "photo.jpg".
    static func freeName(for name: String, among taken: [String]) -> String {
        let taken = Set(taken.map { $0.precomposedStringWithCanonicalMapping.lowercased() })
        func isFree(_ name: String) -> Bool { !taken.contains(name.precomposedStringWithCanonicalMapping.lowercased()) }
        if isFree(name) { return name }
        let ending = (name as NSString).pathExtension
        let base = ending.isEmpty ? name : (name as NSString).deletingPathExtension
        var number = 2
        while true {
            let next = "\(base) \(number)" + (ending.isEmpty ? "" : ".\(ending)")
            if isFree(next) { return next }
            number += 1
        }
    }

    /// A path the way Terminal writes one that is dropped on it. Nil if typing it would press a key.
    static func typedPath(_ path: String) -> String? {
        guard !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }) else { return nil }
        return path.reduce(into: "") { result, character in
            if character.isASCII, !character.isLetter, !character.isNumber, !"/._-+,:@%".contains(character) { result.append("\\") }
            result.append(character)
        }
    }

    // MARK: - Commands

    /// Runs in the home folder. The Mac stops it after 20 seconds.
    func run(_ command: String) async throws -> Output {
        try await decode(request("api/terminal/exec", json: ["command": command]))
    }

    // MARK: - Saved lists

    private struct ListsAnswer: Decodable { let lists: SavedLists.Content? }

    func savedLists() async throws -> SavedLists.Content? {
        let answer: ListsAnswer = try await decode(request("api/lists"))
        return answer.lists
    }

    func save(_ lists: SavedLists.Content) async throws {
        _ = try await send(request("api/lists", json: lists))
    }

    // MARK: - Requests

    private func request(_ path: String, _ query: [URLQueryItem] = []) -> URLRequest {
        var parts = URLComponents(url: address.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            parts.queryItems = query
            // Some servers read a bare plus as a space.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        var request = URLRequest(url: parts.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func request(_ path: String, json: some Encodable) throws -> URLRequest {
        var request = request(path)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(json)
        return request
    }

    private func decode<Answer: Decodable>(_ request: URLRequest) async throws -> Answer {
        let (data, response) = try await reaching { try await Self.session.data(for: request) }
        return try Self.read(Answer.self, from: data, response)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await reaching { try await Self.session.data(for: request) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Self.failure(response, data) }
        return data
    }

    /// A cancelled request stays a cancellation, which nobody needs to be told about.
    private func reaching<Answer>(_ work: () async throws -> Answer) async throws -> Answer {
        do {
            return try await work()
        } catch let error as URLError {
            throw error.code == .cancelled ? CancellationError() : Failure.unreachable
        }
    }

    private static func read<Answer: Decodable>(_ type: Answer.Type, from data: Data, _ response: URLResponse) throws -> Answer {
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw failure(response, data) }
        guard let answer = try? JSONDecoder().decode(type, from: data) else { throw Failure.unsupported }
        return answer
    }

    private static func failure(_ response: URLResponse, _ data: Data) -> Failure {
        struct Problem: Decodable { let error: String }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 413: return .tooLarge
        case 423: return .paused
        default:
            guard let reason = try? JSONDecoder().decode(Problem.self, from: data).error else { return .unreachable }
            return reason == "Not found" ? .unsupported : .refused(reason)
        }
    }
}

/// Hands over a transfer's progress as soon as it starts.
private final class TransferWatcher: NSObject, URLSessionTaskDelegate {
    private let watching: (Progress) -> Void

    init(_ watching: @escaping (Progress) -> Void) { self.watching = watching }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let progress = task.progress, watching = watching
        DispatchQueue.main.async { watching(progress) }
    }
}
