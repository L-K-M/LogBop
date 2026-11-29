import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Reads an initial suffix and then follows a regular UTF-8 file by name.
/// Call `poll()` serially on a worker to keep filesystem access off the UI actor.
public final class LogFileTail {
    public struct Update: Equatable, Sendable {
        public var lines: [String]
        public var fragment: String?
        public var previousFragment: String?
        public var startsNewFile: Bool
        public var atEnd: Bool
        public var waitingForFile: Bool
        public var omittedOlderLines: Bool
    }

    private let path: String
    private let historyLines: Int
    private let historyBytes: Int
    private let chunkSize = 64 * 1024
    private let fragmentLimit = 64 * 1024
    private var file: FileHandle?
    private var identity: Identity?
    private var offset: UInt64 = 0
    private var anchor = Data()
    private var fragment = Data()
    private var skipLeadingFragment = false
    /// Cleared after the first bytes of a newly attached file have been read,
    /// so a UTF-8 BOM is dropped once per file instead of being kept in the
    /// first captured line.
    private var skipByteOrderMark = false

    private struct Identity: Equatable {
        var device: dev_t
        var inode: ino_t

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
        }
    }

    public init(url: URL, historyLines: Int = 40_000, historyBytes: Int = 8 * 1024 * 1024) {
        path = url.path
        self.historyLines = max(1, historyLines)
        self.historyBytes = max(1, historyBytes)
    }

    public func poll() throws -> Update {
        var update = Update(lines: [], fragment: nil, previousFragment: nil, startsNewFile: false, atEnd: true,
                            waitingForFile: false, omittedOlderLines: false)
        var pathInfo = stat()
        if stat(path, &pathInfo) != 0 {
            let error = errno
            guard error == ENOENT else { throw failure(error) }
            update.waitingForFile = true
            if let file { try read(file, into: &update) }
            return update
        }
        guard pathInfo.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else { throw failure(EINVAL) }

        if let file, let identity {
            if Identity(pathInfo) != identity {
                // Drain the renamed descriptor before letting bytes from its
                // replacement enter the parser.
                try read(file, into: &update)
                if !update.lines.isEmpty || !update.atEnd { return update }
            } else if UInt64(pathInfo.st_size) >= offset, try anchorMatches(in: file) {
                try read(file, into: &update)
                return update
            }
        }

        do {
            try connect(&update)
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
            // The path can disappear between stat and open.
            update.waitingForFile = true
            return update
        }
        if let file { try read(file, into: &update) }
        return update
    }

    private func connect(_ update: inout Update) throws {
        // O_NONBLOCK also prevents a substituted FIFO from blocking open()
        // before the descriptor itself has been checked.
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw failure(errno) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw failure(errno) }
        guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else { throw failure(EINVAL) }
        // The history limit applies to data that predates this capture.
        // Every byte in an observed replacement belongs to the live stream.
        let start = file == nil ? try historyStart(in: handle, end: UInt64(info.st_size)) : (offset: UInt64(0), partial: false)
        try handle.seek(toOffset: start.offset)

        if file != nil {
            update.startsNewFile = true
            update.previousFragment = fragmentText
        }
        file = handle
        identity = Identity(info)
        offset = start.offset
        anchor.removeAll(keepingCapacity: true)
        fragment.removeAll(keepingCapacity: true)
        skipLeadingFragment = start.partial
        // Only a capture that really begins at byte zero can start with a BOM.
        skipByteOrderMark = start.offset == 0
        update.omittedOlderLines = start.offset > 0
    }

    private func historyStart(in handle: FileHandle, end: UInt64) throws -> (offset: UInt64, partial: Bool) {
        let earliest = end - min(end, UInt64(historyBytes))
        var cursor = end
        var lines = 0
        while cursor > earliest {
            let size = Int(min(cursor - earliest, UInt64(chunkSize)))
            cursor -= UInt64(size)
            try handle.seek(toOffset: cursor)
            let data = try handle.read(upToCount: size) ?? Data()
            for index in data.indices.reversed() where data[index] == 10 {
                let position = cursor + UInt64(index)
                if position == end - 1 { continue }
                lines += 1
                if lines == historyLines { return (position + 1, false) }
            }
        }
        guard earliest > 0 else { return (0, false) }
        try handle.seek(toOffset: earliest - 1)
        return (earliest, try handle.read(upToCount: 1)?.first != 10)
    }

    private func anchorMatches(in file: FileHandle) throws -> Bool {
        guard !anchor.isEmpty else { return true }
        // A short overlap detects copy-truncate even if new bytes have already
        // grown the file past the previous offset.
        try file.seek(toOffset: offset - UInt64(anchor.count))
        let previous = try file.read(upToCount: anchor.count)
        return previous == anchor
    }

    private func read(_ file: FileHandle, into update: inout Update) throws {
        try file.seek(toOffset: offset)
        // Bound each publication so a writer cannot create an unbounded batch.
        for _ in 0..<8 {
            guard let data = try file.read(upToCount: chunkSize), !data.isEmpty else {
                update.fragment = fragmentText
                return
            }
            offset += UInt64(data.count)
            anchor = Data((anchor + data.suffix(256)).suffix(256))
            var start = data.startIndex
            for index in data.indices where data[index] == 10 {
                if skipLeadingFragment {
                    skipLeadingFragment = false
                } else {
                    appendFragment(data[start..<index])
                    dropByteOrderMarkIfNeeded()
                    update.lines.append(fragmentText ?? "")
                }
                fragment.removeAll(keepingCapacity: true)
                start = index + 1
            }
            if !skipLeadingFragment { appendFragment(data[start...]) }
            dropByteOrderMarkIfNeeded()
        }
        // The batch cap bounds the work per poll, not what the caller learns
        // about a line that is still growing: report the partial line too.
        update.atEnd = false
        update.fragment = fragmentText
    }

    /// Drops one leading UTF-8 BOM from the first bytes of a newly attached
    /// file, so the first captured line does not start with an invisible
    /// U+FEFF (and, in automatic format, does not fail header parsing).
    private func dropByteOrderMarkIfNeeded() {
        guard skipByteOrderMark else { return }
        skipByteOrderMark = false
        guard fragment.count >= 3, fragment[fragment.startIndex] == 0xEF,
              fragment[fragment.startIndex + 1] == 0xBB, fragment[fragment.startIndex + 2] == 0xBF else { return }
        fragment.removeFirst(3)
    }

    private func appendFragment(_ data: Data) {
        // Three lookahead bytes are enough to validate a scalar that crosses
        // the clipping boundary without retaining the rest of the line.
        let remaining = fragmentLimit + 3 - fragment.count
        fragment.append(contentsOf: data.prefix(remaining))
    }

    private var fragmentText: String? {
        guard !fragment.isEmpty else { return nil }
        if fragment.count <= fragmentLimit {
            let bytes = fragment.last == 13 ? fragment.dropLast() : fragment[...]
            return String(decoding: bytes, as: UTF8.self)
        }

        var end = fragmentLimit
        for start in (fragmentLimit - 3)..<fragmentLimit {
            let length: Int
            switch fragment[start] {
            case 0xC2...0xDF: length = 2
            case 0xE0...0xEF: length = 3
            case 0xF0...0xF4: length = 4
            default: continue
            }
            let scalarEnd = start + length
            if scalarEnd > fragmentLimit, scalarEnd <= fragment.count,
               String(bytes: fragment[start..<scalarEnd], encoding: .utf8) != nil {
                end = start
                break
            }
        }
        return String(decoding: fragment.prefix(end), as: UTF8.self) + " … [line truncated]"
    }

    private func failure(_ error: Int32) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(error), userInfo: [NSFilePathErrorKey: path])
    }
}
