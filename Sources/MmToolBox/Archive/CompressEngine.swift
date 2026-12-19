import Foundation
import Darwin
import CArchive

// Making archives with the system libarchive: zip (optionally password-protected), 7z, tar.gz and tar.xz.
// Runs off the main thread, like ArchiveEngine.

enum CompressFormat: String, CaseIterable, Sendable {
    case zip
    case sevenZip = "7z"
    case tarGz = "tar.gz"
    case tarXz = "tar.xz"

    var fileExtension: String { rawValue }

    var label: String {
        switch self {
        case .zip: return "ZIP"
        case .sevenZip: return "7Z"
        case .tarGz: return "TAR.GZ"
        case .tarXz: return "TAR.XZ"
        }
    }

    /// libarchive can encrypt zip only.
    var supportsPassword: Bool { self == .zip }
}

enum ZipEncryption: String, CaseIterable, Sendable {
    /// Strong, but Archive Utility and Windows' built-in unzip can't open it.
    case aes256
    /// The old PKZip scheme: weak, but anything that unzips can open it.
    case zipCrypto
}

/// One file, folder or symlink to put in the archive.
struct CompressEntry: Sendable {
    enum Kind: Sendable {
        case file, directory, symlink
    }

    let source: URL
    /// Path inside the archive: “/”-separated, composed (NFC) so it reads the same on Windows.
    let path: String
    let kind: Kind
    let size: Int64
}

struct CompressScan: Sendable {
    var entries: [CompressEntry] = []
    var fileCount = 0
    var totalBytes: Int64 = 0
    /// Bytes under each chosen item, for the list in the window.
    var bytesPerSource: [URL: Int64] = [:]
}

enum CompressEngine {
    /// Files only a Mac makes for itself: Finder view settings, resource-fork side files, a zip's __MACOSX.
    static func isMacClutter(_ name: String) -> Bool {
        name == ".DS_Store" || name.hasPrefix("._") || name == "__MACOSX" || name == "Icon\r"
    }

    /// Lists everything under `sources`, in archive order (each folder before what's in it).
    /// Two chosen items with the same name get “name 2” inside the archive.
    static func scan(_ sources: [URL], excludingClutter: Bool, cancel: CancelToken) throws -> CompressScan {
        var result = CompressScan()
        var usedTopNames: Set<String> = []

        for source in sources {
            if cancel.isCancelled { throw ArchiveFailure.cancelled }
            var info = stat()
            guard lstat(source.path, &info) == 0 else { continue }
            let topName = uniqueTopName(source.lastPathComponent.precomposedStringWithCanonicalMapping, used: &usedTopNames)
            var bytes: Int64 = 0

            func add(_ url: URL, path: String, mode: mode_t, size: Int64) {
                let type = mode & S_IFMT
                let kind: CompressEntry.Kind
                switch type {
                case S_IFDIR: kind = .directory
                case S_IFLNK: kind = .symlink
                case S_IFREG: kind = .file
                default: return  // sockets, devices, fifos
                }
                result.entries.append(CompressEntry(source: url, path: path, kind: kind, size: kind == .file ? size : 0))
                if kind == .file {
                    result.fileCount += 1
                    result.totalBytes += size
                    bytes += size
                }
            }

            add(source, path: topName, mode: info.st_mode, size: Int64(info.st_size))
            if info.st_mode & S_IFMT == S_IFDIR {
                // readdir rather than FileManager, which never lists “._” files, so unticking the clutter
                // option really keeps everything.
                func walk(_ folder: URL, _ archivePath: String) throws {
                    for name in directoryNames(folder) {
                        if cancel.isCancelled { throw ArchiveFailure.cancelled }
                        if excludingClutter && isMacClutter(name) { continue }
                        let url = folder.appendingPathComponent(name)
                        var child = stat()
                        guard lstat(url.path, &child) == 0 else { continue }
                        let path = archivePath + "/" + name.precomposedStringWithCanonicalMapping
                        add(url, path: path, mode: child.st_mode, size: Int64(child.st_size))
                        // Symlinked folders are stored as links, never followed.
                        if child.st_mode & S_IFMT == S_IFDIR { try walk(url, path) }
                    }
                }
                try walk(source, topName)
            }
            result.bytesPerSource[source] = bytes
        }
        return result
    }

    /// A folder's entries in Finder order, “.” and “..” left out; empty if it can't be read.
    private static func directoryNames(_ folder: URL) -> [String] {
        guard let directory = opendir(folder.path) else { return [] }
        defer { closedir(directory) }
        var names: [String] = []
        while let entry = readdir(directory) {
            let name = withUnsafeBytes(of: entry.pointee.d_name) { raw in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }
            if name != "." && name != ".." { names.append(name) }
        }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private static func uniqueTopName(_ name: String, used: inout Set<String>) -> String {
        var candidate = name
        var number = 2
        while used.contains(candidate.lowercased()) {
            let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
            candidate = ext.isEmpty ? "\(name) \(number)" : "\(stem) \(number).\(ext)"
            number += 1
        }
        used.insert(candidate.lowercased())
        return candidate
    }

    /// Writes the archive to `output` (which must not exist; the caller renames it into place afterwards).
    /// Returns (path, reason) for items that couldn't be read; throws when the archive itself can't be written.
    static func compress(_ scan: CompressScan, to output: URL, format: CompressFormat, password: String?,
                         encryption: ZipEncryption, cancel: CancelToken,
                         progress: (Int64) -> Void) throws -> [(path: String, reason: String)] {
        guard let archive = archive_write_new() else { throw ArchiveFailure.writeFailed("libarchive") }
        defer { archive_write_free(archive) }

        func failure() -> ArchiveFailure {
            .writeFailed(archive_error_string(archive).map { String(cString: $0) } ?? "unknown error")
        }

        var options: [String] = []
        switch format {
        case .zip:
            archive_write_set_format_zip(archive)
            // Flag names as UTF-8 so Windows doesn't read them in its local code page.
            options.append("zip:hdrcharset=UTF-8")
            if let password, !password.isEmpty {
                options.append(encryption == .aes256 ? "zip:encryption=aes256" : "zip:encryption=zipcrypt")
                guard archive_write_set_passphrase(archive, password) == ARCHIVE_OK else { throw failure() }
            }
        case .sevenZip:
            archive_write_set_format_7zip(archive)
            options.append("7zip:compression=lzma2")
        case .tarGz:
            archive_write_set_format_pax_restricted(archive)
            archive_write_add_filter_gzip(archive)
        case .tarXz:
            archive_write_set_format_pax_restricted(archive)
            archive_write_add_filter_xz(archive)
        }
        if !options.isEmpty, archive_write_set_options(archive, options.joined(separator: ",")) < ARCHIVE_WARN {
            throw failure()
        }
        let opened = output.withUnsafeFileSystemRepresentation { archive_write_open_filename(archive, $0) }
        guard opened == ARCHIVE_OK else { throw failure() }

        var failures: [(path: String, reason: String)] = []
        let bufferSize = 1 << 20
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 16)
        defer { buffer.deallocate() }

        for item in scan.entries {
            if cancel.isCancelled { throw ArchiveFailure.cancelled }
            // Look again: the files may have changed since the scan.
            var info = stat()
            guard lstat(item.source.path, &info) == 0 else {
                failures.append((item.path, String(cString: strerror(errno))))
                continue
            }
            guard let entry = archive_entry_new() else { throw ArchiveFailure.writeFailed("out of memory") }
            defer { archive_entry_free(entry) }
            archive_entry_copy_pathname(entry, item.path)
            archive_entry_set_perm(entry, info.st_mode & 0o777)
            archive_entry_set_mtime(entry, info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec)

            switch info.st_mode & S_IFMT {
            case S_IFDIR:
                archive_entry_set_filetype(entry, UInt32(AE_IFDIR))
                archive_entry_set_size(entry, 0)
                try writeHeader(archive, entry, path: item.path, failures: &failures, failure: failure)
            case S_IFLNK:
                var target = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
                let length = readlink(item.source.path, &target, Int(PATH_MAX))
                guard length >= 0 else {
                    failures.append((item.path, String(cString: strerror(errno))))
                    continue
                }
                target[length] = 0
                archive_entry_set_filetype(entry, UInt32(AE_IFLNK))
                archive_entry_copy_symlink(entry, target)
                archive_entry_set_size(entry, 0)
                try writeHeader(archive, entry, path: item.path, failures: &failures, failure: failure)
            case S_IFREG:
                let fd = open(item.source.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
                guard fd >= 0 else {
                    failures.append((item.path, String(cString: strerror(errno))))
                    continue
                }
                defer { close(fd) }
                var opened = stat()
                fstat(fd, &opened)
                let size = Int64(opened.st_size)
                archive_entry_set_filetype(entry, UInt32(AE_IFREG))
                archive_entry_set_size(entry, size)
                guard try writeHeader(archive, entry, path: item.path, failures: &failures, failure: failure) else {
                    continue
                }
                // Exactly `size` bytes go in, as the header promised: a file that shrank meanwhile is padded.
                var remaining = size
                while remaining > 0 {
                    let count = read(fd, buffer, Int(min(Int64(bufferSize), remaining)))
                    if count < 0 && errno == EINTR { continue }
                    let chunk: Int
                    if count > 0 {
                        chunk = count
                    } else {
                        chunk = Int(min(Int64(bufferSize), remaining))
                        buffer.initializeMemory(as: UInt8.self, repeating: 0, count: chunk)
                    }
                    if archive_write_data(archive, buffer, chunk) < 0 { throw failure() }
                    remaining -= Int64(chunk)
                    progress(Int64(chunk))
                    if cancel.isCancelled { throw ArchiveFailure.cancelled }
                }
            default:
                continue
            }
        }
        guard archive_write_close(archive) == ARCHIVE_OK else { throw failure() }
        return failures
    }

    /// Returns false when just this entry was refused; throws when the archive can't go on.
    @discardableResult
    private static func writeHeader(_ archive: OpaquePointer, _ entry: OpaquePointer, path: String,
                                    failures: inout [(path: String, reason: String)],
                                    failure: () -> ArchiveFailure) throws -> Bool {
        let status = archive_write_header(archive, entry)
        if status >= ARCHIVE_WARN { return true }
        if status <= ARCHIVE_FATAL { throw failure() }
        if case .writeFailed(let reason) = failure() { failures.append((path, reason)) }
        return false
    }
}
