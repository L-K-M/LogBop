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
        /// Size of the followed path, or nil while it is missing.
        public var fileSize: UInt64? = nil
    }

    private let path: String
    private let historyLines: Int
    private let historyBytes: Int
    private let chunkSize = 64 * 1024
    private let fragmentLimit = 64 * 1024
    private static let utf8BOM: [UInt8] = [0xEF, 0xBB, 0xBF]
    private let readChunk: (FileHandle, Int) throws -> Data?
    private var state = State()

    private struct State {
        var file: FileHandle?
        var identity: Identity?
        var offset: UInt64 = 0
        var anchor = Data()
        var fragment = Data()
        var skipLeadingFragment = false
        var checkingForBOM = false
    }

    private struct Identity: Equatable {
        var device: dev_t
        var inode: ino_t

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
        }
    }

    public convenience init(url: URL, historyLines: Int = 40_000, historyBytes: Int = 8 * 1024 * 1024) {
        self.init(url: url, historyLines: historyLines, historyBytes: historyBytes) {
            try $0.read(upToCount: $1)
        }
    }

    init(url: URL, historyLines: Int = 40_000, historyBytes: Int = 8 * 1024 * 1024,
         readChunk: @escaping (FileHandle, Int) throws -> Data?) {
        path = url.path
        self.readChunk = readChunk
        self.historyLines = max(1, historyLines)
        self.historyBytes = max(1, historyBytes)
    }

    public func poll() throws -> Update {
        // A throwing poll publishes no bytes. Keep the old descriptor and
        // bookkeeping so a retry can seek to the last published offset.
        let previous = state
        do {
            return try pollFile()
        } catch {
            state = previous
            throw error
        }
    }

    private func pollFile() throws -> Update {
        var update = Update(lines: [], fragment: nil, previousFragment: nil, startsNewFile: false, atEnd: true,
                            waitingForFile: false, omittedOlderLines: false)
        var pathInfo = stat()
        if stat(path, &pathInfo) != 0 {
            let error = errno
            guard error == ENOENT else { throw failure(error) }
            update.waitingForFile = true
            if let file = state.file { try read(file, into: &update) }
            return update
        }
        guard pathInfo.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else { throw failure(EINVAL) }
        update.fileSize = UInt64(pathInfo.st_size)

        if let file = state.file, let identity = state.identity {
            if Identity(pathInfo) != identity {
                // A temp-plus-rename rewrite (`rsync`, `sed -i`, an editor's
                // safe save) usually contains every byte already read plus new
                // ones. When it provably continues the stream, adopt it at the
                // previous offset instead of replaying the old prefix into
                // history.
                if let adopted = tryAdoptingAppendOnlyRewrite() {
                    do {
                        try read(adopted, into: &update)
                        return update
                    } catch {
                    try? adopted.close()
                        throw error
                    }
                }
                // Drain the renamed descriptor before letting bytes from its
                // replacement enter the parser.
                try read(file, into: &update)
                if !update.lines.isEmpty || !update.atEnd { return update }
            } else if UInt64(pathInfo.st_size) >= state.offset, try anchorMatches(in: file) {
                try read(file, into: &update)
                return update
            }
        }

        do {
            try connect(&update)
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
            // The path can disappear between stat and open.
            update.fileSize = nil
            update.waitingForFile = true
            return update
        }
        if let file = state.file { try read(file, into: &update) }
        return update
    }

    /// Adopts a replacement inode that continues the current stream.
    ///
    /// The new regular file must be at least as long as the published offset,
    /// reproduce the anchor bytes immediately before it, and leave no partial
    /// line pending: only then is every byte after `offset` known to be new.
    /// Returns the adopted handle, or nil when the replacement is a rotation,
    /// truncation or an unreadable transient state.
    private func tryAdoptingAppendOnlyRewrite() -> FileHandle? {
        guard !state.anchor.isEmpty, state.fragment.isEmpty,
              !state.skipLeadingFragment, !state.checkingForBOM else { return nil }
        // O_NONBLOCK also keeps a substituted special file from blocking open().
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0,
              info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              UInt64(info.st_size) >= state.offset else { return nil }
        do {
            try handle.seek(toOffset: state.offset - UInt64(state.anchor.count))
            guard try handle.read(upToCount: state.anchor.count) == state.anchor else { return nil }
        } catch {
            return nil
        }
        state = State(file: handle, identity: Identity(info), offset: state.offset,
                      anchor: state.anchor, fragment: state.fragment,
                      skipLeadingFragment: state.skipLeadingFragment,
                      checkingForBOM: state.checkingForBOM)
        return handle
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
        let start = state.file == nil ? try historyStart(in: handle, end: UInt64(info.st_size)) : (offset: UInt64(0), partial: false)
        try handle.seek(toOffset: start.offset)

        if state.file != nil {
            update.startsNewFile = true
            update.previousFragment = fragmentText
        }
        state = State(file: handle, identity: Identity(info), offset: start.offset,
                      skipLeadingFragment: start.partial, checkingForBOM: start.offset == 0)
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
        guard !state.anchor.isEmpty else { return true }
        // A short overlap detects copy-truncate even if new bytes have already
        // grown the file past the previous offset.
        try file.seek(toOffset: state.offset - UInt64(state.anchor.count))
        let previous = try file.read(upToCount: state.anchor.count)
        return previous == state.anchor
    }

    private func read(_ file: FileHandle, into update: inout Update) throws {
        try file.seek(toOffset: state.offset)
        // Bound each publication so a writer cannot create an unbounded batch.
        for _ in 0..<8 {
            guard let data = try readChunk(file, chunkSize), !data.isEmpty else {
                update.fragment = state.checkingForBOM ? nil : fragmentText
                return
            }
            state.offset += UInt64(data.count)
            state.anchor = Data((state.anchor + data.suffix(256)).suffix(256))
            var start = data.startIndex
            for index in data.indices where data[index] == 10 {
                if state.skipLeadingFragment {
                    state.skipLeadingFragment = false
                } else {
                    appendFragment(data[start..<index], endsLine: true)
                    update.lines.append(fragmentText ?? "")
                }
                state.fragment.removeAll(keepingCapacity: true)
                start = index + 1
            }
            if !state.skipLeadingFragment { appendFragment(data[start...]) }
        }
        update.atEnd = false
        update.fragment = state.checkingForBOM ? nil : fragmentText
    }

    private func appendFragment(_ data: Data, endsLine: Bool = false) {
        // Three lookahead bytes are enough to validate a scalar that crosses
        // the clipping boundary without retaining the rest of the line.
        let remaining = fragmentLimit + 3 - state.fragment.count
        state.fragment.append(contentsOf: data.prefix(remaining))

        guard state.checkingForBOM else { return }
        if state.fragment.starts(with: Self.utf8BOM) {
            state.fragment = Data(state.fragment.dropFirst(Self.utf8BOM.count))
            state.checkingForBOM = false
        } else if endsLine || !Self.utf8BOM.starts(with: state.fragment) {
            state.checkingForBOM = false
        }
    }

    private var fragmentText: String? {
        let fragment = state.fragment
        guard !fragment.isEmpty else { return nil }
        // A CR immediately before LF does not count toward the payload limit.
        // Keep the same normalization for a preview whose LF has yet to arrive.
        let payloadCount = fragment.count - (fragment.last == 13 ? 1 : 0)
        if payloadCount <= fragmentLimit {
            return String(decoding: fragment.prefix(payloadCount), as: UTF8.self)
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
