import CryptoKit
import Foundation

/// A version of Eddy that is ready to download.
public struct Release: Equatable, Sendable {
    public var version: String
    /// What changed, as written for the release.
    public var notes: String
    public var page: URL
    /// The disk image, with the checksum GitHub worked out when it was uploaded.
    public var image: URL
    public var sha256: String

    /// The request carries nothing about you or your usage.
    public static let source = URL(string: "https://api.github.com/repos/LakshyaSingh/eddy/releases/latest")!

    public enum Failure: LocalizedError {
        case server(Int), unreadable, damaged
        public var errorDescription: String? {
            switch self {
            case .server(403), .server(429): "GitHub is taking no more requests for now. Try again in an hour."
            case .server(let code): "GitHub answered with an error (\(code))."
            case .unreadable: "The release was not in the expected format."
            case .damaged: "The download does not match what was published, so nothing was installed."
            }
        }
    }

    public init(json data: Data) throws {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let tag = root["tag_name"] as? String,
              let page = (root["html_url"] as? String).flatMap(URL.init), page.scheme == "https",
              let asset = (root["assets"] as? [[String: Any]])?.first(where: { ($0["name"] as? String)?.hasSuffix(".dmg") == true }),
              let image = (asset["browser_download_url"] as? String).flatMap(URL.init), image.scheme == "https",
              let digest = asset["digest"] as? String, digest.hasPrefix("sha256:"), digest.count == 71 else { throw Failure.unreadable }
        version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        notes = root["body"] as? String ?? ""
        self.page = page
        self.image = image
        sha256 = String(digest.dropFirst(7)).lowercased()
    }

    public static func latest() async throws -> Release { try Release(json: await get(source)) }

    /// The checked disk image, as a file in `folder`.
    public func download(to folder: URL) async throws -> URL {
        let data = try await Self.get(image)
        guard matches(data) else { throw Failure.damaged }
        let file = folder.appending(path: "Eddy.dmg")
        try data.write(to: file)
        return file
    }

    public func matches(_ data: Data) -> Bool { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == sha256 }

    public func isNewer(than other: String) -> Bool { version.compare(other, options: .numeric) == .orderedDescending }

    private static func get(_ url: URL) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        let (data, response) = try await URLSession(configuration: configuration).data(from: url)
        if let code = (response as? HTTPURLResponse)?.statusCode, code != 200 { throw Failure.server(code) }
        return data
    }
}

/// Puts a new version of an app in place of the old one.
public enum AppSwap {
    /// Exchanges what is inside the two apps in one step, so there is never half an app. The app's own folder stays, because to
    /// Spotlight a new folder is another app, and it may list both until the next restart. `new` holds the old version afterwards.
    public static func swap(_ app: URL, with new: URL) throws {
        let fm = FileManager.default
        if renamex_np(new.appending(path: "Contents").path, app.appending(path: "Contents").path, UInt32(RENAME_SWAP)) == 0 {
            // macOS looks at this date to notice a new version.
            try? fm.setAttributes([.modificationDate: Date.now], ofItemAtPath: app.path)
        } else {
            // Not every disk can exchange folders.
            _ = try fm.replaceItemAt(app, withItemAt: new)
        }
    }
}

public enum RunningProgram {
    /// The path a process was started from. Where its file is now would not do: an update moves the old file away and deletes it.
    public static func started(_ id: pid_t) -> String? {
        var what = [CTL_KERN, KERN_PROCARGS2, id], size = 0
        guard sysctl(&what, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        // First the number of arguments, then the path.
        guard sysctl(&what, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return nil }
        return String(decoding: bytes[4..<size].prefix { $0 != 0 }, as: UTF8.self)
    }
}
