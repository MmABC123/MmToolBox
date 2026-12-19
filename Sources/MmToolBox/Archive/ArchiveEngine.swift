import Foundation
import Darwin
import CArchive

// Reading and extracting archives with the libarchive that ships in macOS: zip, 7z, rar, tar (plain,
// gz, bz2, xz, zstd), iso, cpio, xar, cab and more. Nothing here touches the UI; it runs off the main thread.

private let ARCHIVE_EOF: Int32 = 1
private let ARCHIVE_OK: Int32 = 0
private let ARCHIVE_RETRY: Int32 = -10
private let ARCHIVE_WARN: Int32 = -20
private let ARCHIVE_FATAL: Int32 = -30

private let AE_IFMT: mode_t = 0o170000
private let AE_IFREG: mode_t = 0o100000
private let AE_IFLNK: mode_t = 0o120000
private let AE_IFDIR: mode_t = 0o040000

/// One entry of an archive, as listed.
struct ArchiveItem: Sendable {
    enum Kind: Sendable {
        case file
        case directory
        case symlink
        /// A tar hard link: same contents as the earlier entry at `linkTarget`.
        case hardlink
    }

    /// Position in the archive; extraction finds entries again by it.
    let index: Int
    /// Decoded path with empty, `.` and `..` parts dropped, so nothing can land outside the destination.
    let components: [String]
    let kind: Kind
    let size: Int64?
    let modified: Date?
    let permissions: mode_t
    /// Symlink target as stored, or the hard link's target path (sanitized like `components`).
    let linkTarget: String?
    let isEncrypted: Bool

    /// macOS's resource-fork side files (`__MACOSX/…`), which only make sense to Archive Utility.
    var isAppleDoubleJunk: Bool { components.first == "__MACOSX" }
}

struct ArchiveListing: Sendable {
    let formatName: String
    let items: [ArchiveItem]
    /// A lone compressed file (notes.txt.gz) rather than an archive: one item, read in libarchive's raw mode.
    var isSingleFile = false
    var hasEncryptedItems: Bool { items.contains(where: \.isEncrypted) }
}

enum ArchiveFailure: Error, Equatable, Sendable {
    case passwordRequired
    case wrongPassword
    /// libarchive couldn't read the archive (damaged, unsupported, encrypted headers).
    case unreadable(String)
    /// Writing to the destination failed (disk full, no permission).
    case writeFailed(String)
    case cancelled
}

/// Set from the main thread, read by the worker between blocks.
final class CancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
    }
}

struct ExtractionReport: Sendable {
    var extractedCount = 0
    /// (archive path, reason) for entries that couldn't be written; the rest still were.
    var failures: [(path: String, reason: String)] = []
}

enum ArchiveEngine {
    /// libarchive converts names stored as UTF-16 (7z, rar) to the C locale's charset, and a GUI app starts
    /// in the "C" locale, which can't hold Chinese. Call once at launch, before any archive is read.
    static func prepareLocale() {
        setlocale(LC_CTYPE, "UTF-8")
    }

    // MARK: - Listing

    static func list(_ url: URL, password: String?, cancel: CancelToken) throws -> ArchiveListing {
        do {
            return try listArchive(url, password: password, cancel: cancel)
        } catch ArchiveFailure.unreadable(let message) {
            // Not an archive libarchive knows. If it's one compressed file (.gz, .bz2, .xz, .Z, .lz, .lzma),
            // show that file; otherwise report the original error.
            do {
                return try listSingleFile(url, cancel: cancel)
            } catch ArchiveFailure.cancelled {
                throw ArchiveFailure.cancelled
            } catch {
                throw ArchiveFailure.unreadable(message)
            }
        }
    }

    /// Reads the whole stream once to learn its unpacked size, so the list and the progress bar have one.
    private static func listSingleFile(_ url: URL, cancel: CancelToken) throws -> ArchiveListing {
        let reader = try Reader(url: url, password: nil, singleFile: true)
        // Filter 0 is the outermost decompressor; a plain file has only the pass-through "none" filter.
        guard archive_filter_count(reader.handle) > 1, try reader.nextEntry() != nil else {
            throw ArchiveFailure.unreadable("not a compressed file")
        }
        var size: Int64 = 0
        while true {
            var buffer: UnsafeRawPointer?
            var length = 0
            var offset: Int64 = 0
            let status = archive_read_data_block(reader.handle, &buffer, &length, &offset)
            if status == ARCHIVE_EOF { break }
            if status < ARCHIVE_WARN { throw reader.failure() }
            size = max(size, offset + Int64(length))
            if cancel.isCancelled { throw ArchiveFailure.cancelled }
        }
        let filter = archive_filter_name(reader.handle, 0).map { String(cString: $0) } ?? "compressed"
        // “notes.txt.gz” → “notes.txt”; a name without an extension gets “.out”.
        let name = url.pathExtension.isEmpty ? url.lastPathComponent + ".out" : url.deletingPathExtension().lastPathComponent
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let item = ArchiveItem(index: 0, components: [name], kind: .file, size: size, modified: modified,
                               permissions: 0o644, linkTarget: nil, isEncrypted: false)
        return ArchiveListing(formatName: filter, items: [item], isSingleFile: true)
    }

    private static func listArchive(_ url: URL, password: String?, cancel: CancelToken) throws -> ArchiveListing {
        let reader = try Reader(url: url, password: password)
        struct Raw {
            var path: [UInt8]
            var kind: ArchiveItem.Kind
            var size: Int64?
            var modified: Date?
            var permissions: mode_t
            var link: [UInt8]?
            var encrypted: Bool
        }
        var raws: [Raw] = []
        while let entry = try reader.nextEntry() {
            if cancel.isCancelled { throw ArchiveFailure.cancelled }
            let type = archive_entry_filetype(entry) & AE_IFMT
            let hardlink = archive_entry_hardlink(entry)
            let kind: ArchiveItem.Kind
            var link: [UInt8]?
            if let hardlink {
                kind = .hardlink
                link = bytes(hardlink)
            } else if type == AE_IFDIR {
                kind = .directory
            } else if type == AE_IFLNK {
                kind = .symlink
                link = archive_entry_symlink(entry).map(bytes)
            } else if type == AE_IFREG || type == 0 {
                kind = .file
            } else {
                continue  // devices, fifos, sockets: nothing to extract for a user
            }
            raws.append(Raw(
                path: archive_entry_pathname(entry).map(bytes) ?? Array("item-\(raws.count)".utf8),
                kind: kind,
                size: archive_entry_size_is_set(entry) != 0 ? archive_entry_size(entry) : nil,
                modified: archive_entry_mtime_is_set(entry) != 0
                    ? Date(timeIntervalSince1970: TimeInterval(archive_entry_mtime(entry))) : nil,
                permissions: archive_entry_perm(entry),
                link: link,
                encrypted: archive_entry_is_encrypted(entry) != 0
            ))
        }
        let format = archive_format_name(reader.handle).map { String(cString: $0) } ?? "Archive"
        let encoding = legacyEncoding(for: raws.map(\.path) + raws.compactMap(\.link))
        let splitsBackslash = format.uppercased().contains("ZIP")

        var items: [ArchiveItem] = []
        items.reserveCapacity(raws.count)
        for (index, raw) in raws.enumerated() {
            let name = decode(raw.path, legacy: encoding)
            let target = raw.link.map { decode($0, legacy: encoding) }
            items.append(ArchiveItem(
                index: index,
                components: sanitizedComponents(name, splitsBackslash: splitsBackslash),
                kind: raw.kind,
                size: raw.size,
                modified: raw.modified,
                permissions: raw.permissions,
                linkTarget: raw.kind == .hardlink
                    ? target.map { sanitizedComponents($0, splitsBackslash: splitsBackslash).joined(separator: "/") }
                    : target,
                isEncrypted: raw.encrypted
            ))
        }
        return ArchiveListing(formatName: format, items: items)
    }

    // MARK: - Extraction

    /// Writes the entries in `targets` (archive index → destination URL). Destinations must not exist yet;
    /// the caller puts everything under a folder or file name it has just reserved. Symlinks are made last,
    /// so no file is ever written through one.
    static func extract(_ url: URL, listing: ArchiveListing, targets: [Int: URL], password: String?,
                        cancel: CancelToken, progress: (Int64) -> Void) throws -> ExtractionReport {
        let reader = try Reader(url: url, password: password, singleFile: listing.isSingleFile)
        let quarantine = quarantineData(of: url)
        var report = ExtractionReport()
        var remaining = targets.count
        var writtenFiles: [String: URL] = [:]
        var links: [(ArchiveItem, URL)] = []
        var index = -1
        let fileManager = FileManager.default

        while remaining > 0, let _ = try reader.nextEntry() {
            index += 1
            if cancel.isCancelled { throw ArchiveFailure.cancelled }
            guard let destination = targets[index], index < listing.items.count else { continue }
            let item = listing.items[index]
            remaining -= 1
            switch item.kind {
            case .directory:
                do {
                    try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
                    report.extractedCount += 1
                } catch {
                    report.failures.append((item.components.joined(separator: "/"), error.localizedDescription))
                }
            case .file:
                if let reason = try writeFile(reader, item: item, to: destination, quarantine: quarantine,
                                              cancel: cancel, progress: progress) {
                    report.failures.append((item.components.joined(separator: "/"), reason))
                } else {
                    report.extractedCount += 1
                    writtenFiles[item.components.joined(separator: "/")] = destination
                }
            case .symlink, .hardlink:
                links.append((item, destination))
            }
        }

        // Hard links become copies of the file they point at (when that file was extracted too).
        for (item, destination) in links where item.kind == .hardlink {
            let path = item.components.joined(separator: "/")
            guard let target = item.linkTarget, let source = writtenFiles[target] else {
                report.failures.append((path, "linked file \(item.linkTarget ?? "?") wasn't extracted"))
                continue
            }
            do {
                try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fileManager.copyItem(at: source, to: destination)
                report.extractedCount += 1
            } catch {
                report.failures.append((path, error.localizedDescription))
            }
        }
        for (item, destination) in links where item.kind == .symlink {
            let path = item.components.joined(separator: "/")
            do {
                try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fileManager.createSymbolicLink(atPath: destination.path, withDestinationPath: item.linkTarget ?? "")
                report.extractedCount += 1
            } catch {
                report.failures.append((path, error.localizedDescription))
            }
        }
        return report
    }

    /// Streams one file entry to disk. Returns a reason when just this entry failed; throws when the whole
    /// extraction has to stop (password, damaged archive, disk full, cancel).
    private static func writeFile(_ reader: Reader, item: ArchiveItem, to destination: URL, quarantine: Data?,
                                  cancel: CancelToken, progress: (Int64) -> Void) throws -> String? {
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
        } catch {
            return error.localizedDescription
        }
        let fd = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return String(cString: strerror(errno)) }
        var keep = false
        defer {
            close(fd)
            if !keep { unlink(destination.path) }
        }

        while true {
            var buffer: UnsafeRawPointer?
            var size = 0
            var offset: Int64 = 0
            let status = archive_read_data_block(reader.handle, &buffer, &size, &offset)
            if status == ARCHIVE_EOF { break }
            if status < ARCHIVE_WARN {
                let failure = reader.failure()
                switch failure {
                case .passwordRequired, .wrongPassword: throw failure
                default:
                    if status <= ARCHIVE_FATAL { throw failure }
                    if case .unreadable(let message) = failure { return message }
                    return "read error"
                }
            }
            if size > 0, let buffer {
                var written = 0
                while written < size {
                    let result = pwrite(fd, buffer + written, size - written, off_t(offset) + off_t(written))
                    if result < 0 {
                        if errno == EINTR { continue }
                        throw ArchiveFailure.writeFailed(String(cString: strerror(errno)))
                    }
                    written += result
                }
                progress(Int64(size))
            }
            if cancel.isCancelled { throw ArchiveFailure.cancelled }
        }

        // A sparse file's last hole isn't written as data; give the file its full length.
        if let size = item.size, size >= 0 { ftruncate(fd, off_t(size)) }
        // Keep the execute bits, never setuid/sticky or group/world write; the owner can always read and write.
        fchmod(fd, (item.permissions & 0o755) | 0o600)
        if let quarantine {
            _ = quarantine.withUnsafeBytes { fsetxattr(fd, "com.apple.quarantine", $0.baseAddress, $0.count, 0, 0) }
        }
        if let modified = item.modified {
            let seconds = modified.timeIntervalSince1970.rounded(.down)
            var times = [timespec(tv_sec: 0, tv_nsec: Int(UTIME_OMIT)),
                         timespec(tv_sec: Int(seconds), tv_nsec: 0)]
            futimens(fd, &times)
        }
        keep = true
        return nil
    }

    /// Files from a downloaded archive stay marked as downloaded, as Archive Utility does, so Gatekeeper
    /// still checks an app that came out of it.
    private static func quarantineData(of url: URL) -> Data? {
        let name = "com.apple.quarantine"
        let length = getxattr(url.path, name, nil, 0, 0, 0)
        guard length > 0 else { return nil }
        var data = Data(count: length)
        let read = data.withUnsafeMutableBytes { getxattr(url.path, name, $0.baseAddress, length, 0, 0) }
        return read > 0 ? data.prefix(read) : nil
    }

    // MARK: - Names

    private static func bytes(_ pointer: UnsafePointer<CChar>) -> [UInt8] {
        Array(UnsafeBufferPointer(start: pointer, count: strlen(pointer))).map { UInt8(bitPattern: $0) }
    }

    /// Zips made on Windows store names in the PC's code page, without saying which. When some names aren't
    /// UTF-8, pick the first legacy encoding that reads all of them: Chinese (GB18030) first, then Japanese,
    /// Traditional Chinese, and DOS Latin as the encoding the zip format falls back to.
    private static func legacyEncoding(for names: [[UInt8]]) -> String.Encoding {
        let foreign = names.filter { String(bytes: $0, encoding: .utf8) == nil }
        guard !foreign.isEmpty else { return .utf8 }
        let candidates: [String.Encoding] = [
            cfEncoding(.GB_18030_2000), .shiftJIS, cfEncoding(.big5), cfEncoding(.dosLatinUS)
        ]
        return candidates.first { encoding in foreign.allSatisfy { String(bytes: $0, encoding: encoding) != nil } }
            ?? .isoLatin1
    }

    private static func cfEncoding(_ encoding: CFStringEncodings) -> String.Encoding {
        String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue)))
    }

    private static func decode(_ raw: [UInt8], legacy: String.Encoding) -> String {
        String(bytes: raw, encoding: .utf8)
            ?? String(bytes: raw, encoding: legacy)
            ?? String(decoding: raw, as: UTF8.self)
    }

    static func sanitizedComponents(_ path: String, splitsBackslash: Bool) -> [String] {
        path.split(whereSeparator: { $0 == "/" || (splitsBackslash && $0 == "\\") })
            .map(String.init)
            .filter { $0 != "." && $0 != ".." && !$0.isEmpty }
            // macOS stores names decomposed; keep them as Finder would write them.
            .map { $0.precomposedStringWithCanonicalMapping }
    }

    // MARK: - libarchive handle

    private final class Reader {
        let handle: OpaquePointer
        private let password: String?

        init(url: URL, password: String?, singleFile: Bool = false) throws {
            guard let handle = archive_read_new() else { throw ArchiveFailure.unreadable("libarchive") }
            self.handle = handle
            self.password = password
            archive_read_support_filter_all(handle)
            if singleFile {
                archive_read_support_format_raw(handle)
            } else {
                archive_read_support_format_all(handle)
            }
            if let password, !password.isEmpty {
                archive_read_add_passphrase(handle, password)
            }
            let status = url.withUnsafeFileSystemRepresentation { path in
                archive_read_open_filename(handle, path, 1 << 16)
            }
            if status != ARCHIVE_OK { throw failure() }
        }

        deinit {
            archive_read_free(handle)
        }

        func nextEntry() throws -> OpaquePointer? {
            var entry: OpaquePointer?
            while true {
                let status = archive_read_next_header(handle, &entry)
                switch status {
                case ARCHIVE_OK, ARCHIVE_WARN: return entry
                case ARCHIVE_EOF: return nil
                case ARCHIVE_RETRY: continue
                default: throw failure()
                }
            }
        }

        func failure() -> ArchiveFailure {
            let message = archive_error_string(handle).map { String(cString: $0) } ?? "unknown error"
            if message.lowercased().contains("passphrase") {
                return (password ?? "").isEmpty ? .passwordRequired : .wrongPassword
            }
            return .unreadable(message)
        }
    }
}
