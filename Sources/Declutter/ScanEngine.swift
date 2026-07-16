import Foundation
import CryptoKit

/// Walks a directory tree, collects large files, and detects duplicates.
///
/// Duplicate detection is three-tiered so large files are only fully read
/// when necessary: group by exact size, then by a hash of the first 256 KB,
/// then confirm with a full streaming SHA-256.
enum ScanEngine {

    static func scan(
        root: URL,
        largeFileMin: Int64,
        duplicateMin: Int64,
        progress: @escaping @Sendable (ScanProgress) -> Void
    ) async -> ScanResult {
        var result = ScanResult()
        var bySize: [Int64: [FileItem]] = [:]
        var largeCandidates: [FileItem] = []
        // Per-directory file listing (all sizes) for duplicate-folder detection.
        var dirFiles: [String: [(name: String, size: Int64)]] = [:]
        // Directories directly containing packages or symlinks — their contents
        // can't be fully compared, so folders containing them are never offered
        // as duplicate folders.
        var opaqueDirs = Set<String>()
        // Full-content hashes computed during file dedup, reused for folders.
        var fullHashCache: [String: String] = [:]

        // Stage 1: enumerate the tree.
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .fileSizeKey, .contentModificationDateKey,
            .isPackageKey, .isSymbolicLinkKey,
        ]
        let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true }
        )

        var reporter = ThrottledReporter(progress)
        var finished = false
        var cancelled = false
        // Each iteration runs in an explicit autoreleasepool: the Foundation
        // calls here autorelease per-file objects, and with no run loop on
        // this task the pool would otherwise grow for the entire scan.
        while !finished && !cancelled {
            autoreleasepool {
                guard let url = enumerator?.nextObject() as? URL else {
                    finished = true
                    return
                }
                if Task.isCancelled {
                    cancelled = true
                    return
                }
                guard let values = try? url.resourceValues(forKeys: keys) else { return }
                if values.isSymbolicLink == true || values.isPackage == true {
                    opaqueDirs.insert(url.deletingLastPathComponent().path)
                    return
                }
                guard values.isRegularFile == true,
                      let size = values.fileSize.map(Int64.init)
                else { return }

                result.filesScanned += 1
                result.bytesSeen += size

                let item = FileItem(url: url, size: size, modified: values.contentModificationDate)
                if size >= largeFileMin {
                    largeCandidates.append(item)
                }
                if size >= duplicateMin {
                    bySize[size, default: []].append(item)
                }
                dirFiles[url.deletingLastPathComponent().path, default: []]
                    .append((url.lastPathComponent, size))

                reporter.report(ScanProgress(
                    stage: "Scanning files…",
                    detail: url.deletingLastPathComponent().path,
                    filesScanned: result.filesScanned,
                    bytesSeen: result.bytesSeen
                ))
            }
        }
        if cancelled {
            result.wasCancelled = true
            return result
        }

        result.largeFiles = Array(largeCandidates.sorted { $0.size > $1.size }.prefix(500))

        // Stage 2: hash same-size candidates to confirm duplicates.
        let candidates = bySize.values.filter { $0.count > 1 }
        let totalToHash = candidates.reduce(0) { $0 + $1.count }
        var hashed = 0

        for sameSize in candidates {
            if Task.isCancelled {
                result.wasCancelled = true
                break
            }

            var byPartial: [String: [FileItem]] = [:]
            for item in sameSize {
                hashed += 1
                reporter.report(ScanProgress(
                    stage: "Comparing possible duplicates…",
                    detail: item.name,
                    filesScanned: result.filesScanned,
                    bytesSeen: result.bytesSeen,
                    fraction: totalToHash > 0 ? Double(hashed) / Double(totalToHash) : nil
                ))
                autoreleasepool {
                    guard let partial = try? hash(of: item.url, limit: 256 * 1024) else { return }
                    byPartial[partial, default: []].append(item)
                }
            }

            for stillMatching in byPartial.values where stillMatching.count > 1 {
                var byFull: [String: [FileItem]] = [:]
                for item in stillMatching {
                    autoreleasepool {
                        guard let full = try? hash(of: item.url, limit: nil) else { return }
                        fullHashCache[item.url.path] = full
                        byFull[full, default: []].append(item)
                    }
                }
                for confirmed in byFull.values where confirmed.count > 1 {
                    let sorted = confirmed.sorted { $0.url.path < $1.url.path }
                    result.duplicateGroups.append(DuplicateGroup(files: sorted))
                }
            }
        }

        result.duplicateGroups.sort { $0.wastedBytes > $1.wastedBytes }

        // Stage 3: duplicate folders.
        if !result.wasCancelled {
            result.duplicateFolderGroups = findDuplicateFolders(
                rootPath: root.path,
                dirFiles: dirFiles,
                opaqueDirs: opaqueDirs,
                minSize: duplicateMin,
                fullHashCache: &fullHashCache,
                scanned: result.filesScanned,
                bytesSeen: result.bytesSeen,
                reporter: &reporter,
                cancelled: &result.wasCancelled
            )
        }

        progress(ScanProgress(
            stage: "Done",
            filesScanned: result.filesScanned,
            bytesSeen: result.bytesSeen
        ))
        return result
    }

    /// Finds folders whose entire file trees are identical: same relative
    /// structure, names, sizes, and file contents. Nested groups that are
    /// fully implied by a duplicated parent folder are suppressed.
    private static func findDuplicateFolders(
        rootPath: String,
        dirFiles: [String: [(name: String, size: Int64)]],
        opaqueDirs: Set<String>,
        minSize: Int64,
        fullHashCache: inout [String: String],
        scanned: Int,
        bytesSeen: Int64,
        reporter: inout ThrottledReporter,
        cancelled: inout Bool
    ) -> [DuplicateFolderGroup] {
        // Build the directory tree bottom-up from the files we saw.
        var childDirs: [String: Set<String>] = [:]
        var knownDirs = Set(dirFiles.keys)
        for dir in dirFiles.keys {
            var child = dir
            while child != rootPath, child.count > rootPath.count, child != "/" {
                let parent = (child as NSString).deletingLastPathComponent
                childDirs[parent, default: []].insert(child)
                if !knownDirs.insert(parent).inserted { break }
                child = parent
            }
        }
        knownDirs.remove(rootPath)

        // Structural signature per folder: hash of the sorted (name, size)
        // entries of its files plus the signatures of its subfolders.
        var sigCache: [String: (sig: String, size: Int64, count: Int, opaque: Bool)] = [:]
        func structure(of dir: String) -> (sig: String, size: Int64, count: Int, opaque: Bool) {
            if let cached = sigCache[dir] { return cached }
            var hasher = SHA256()
            var total: Int64 = 0
            var count = 0
            var opaque = opaqueDirs.contains(dir)
            for file in (dirFiles[dir] ?? []).sorted(by: { $0.name < $1.name }) {
                hasher.update(data: Data("f|\(file.name)|\(file.size)\n".utf8))
                total += file.size
                count += 1
            }
            for sub in (childDirs[dir] ?? []).sorted() {
                let child = structure(of: sub)
                hasher.update(data: Data("d|\((sub as NSString).lastPathComponent)|\(child.sig)\n".utf8))
                total += child.size
                count += child.count
                opaque = opaque || child.opaque
            }
            let entry = (hexString(hasher.finalize()), total, count, opaque)
            sigCache[dir] = entry
            return entry
        }

        var bySig: [String: [String]] = [:]
        for dir in knownDirs {
            let info = structure(of: dir)
            guard !info.opaque, info.count > 0, info.size >= minSize else { continue }
            bySig[info.sig, default: []].append(dir)
        }
        let candidates = bySig.values.filter { $0.count > 1 }

        // All files under a folder as (relative path, absolute path).
        func filesUnder(_ dir: String, relPrefix: String = "") -> [(rel: String, path: String)] {
            var out: [(String, String)] = []
            for file in dirFiles[dir] ?? [] {
                out.append((relPrefix + file.name, dir + "/" + file.name))
            }
            for sub in childDirs[dir] ?? [] {
                let subName = (sub as NSString).lastPathComponent
                out.append(contentsOf: filesUnder(sub, relPrefix: relPrefix + subName + "/"))
            }
            return out
        }

        // Confirm structural matches by hashing every file's contents.
        let totalToVerify = candidates.reduce(0) { $0 + $1.reduce(0) { $0 + (sigCache[$1]?.count ?? 0) } }
        var verifiedCount = 0
        var confirmed: [[String]] = []

        for group in candidates {
            if Task.isCancelled {
                cancelled = true
                break
            }
            var byContent: [String: [String]] = [:]
            for dir in group {
                var hasher = SHA256()
                var readable = true
                for file in filesUnder(dir).sorted(by: { $0.rel < $1.rel }) {
                    if Task.isCancelled {
                        readable = false
                        break
                    }
                    verifiedCount += 1
                    reporter.report(ScanProgress(
                        stage: "Comparing folders…",
                        detail: file.path,
                        filesScanned: scanned,
                        bytesSeen: bytesSeen,
                        fraction: totalToVerify > 0 ? Double(verifiedCount) / Double(totalToVerify) : nil
                    ))
                    let contentHash: String
                    if let cached = fullHashCache[file.path] {
                        contentHash = cached
                    } else if let computed = autoreleasepool(invoking: {
                        try? hash(of: URL(fileURLWithPath: file.path), limit: nil)
                    }) {
                        fullHashCache[file.path] = computed
                        contentHash = computed
                    } else {
                        readable = false
                        break
                    }
                    hasher.update(data: Data("\(file.rel)|\(contentHash)\n".utf8))
                }
                guard readable else { continue }
                byContent[hexString(hasher.finalize()), default: []].append(dir)
            }
            for same in byContent.values where same.count > 1 {
                confirmed.append(same.sorted())
            }
        }

        // Suppress groups fully implied by a duplicated ancestor folder
        // (if A and B are duplicates, A/sub and B/sub are too — noise).
        var groupOf: [String: Int] = [:]
        for (index, group) in confirmed.enumerated() {
            for dir in group { groupOf[dir] = index }
        }
        func duplicatedAncestor(of dir: String) -> String? {
            var parent = (dir as NSString).deletingLastPathComponent
            while parent.count > rootPath.count, parent != "/" {
                if groupOf[parent] != nil { return parent }
                parent = (parent as NSString).deletingLastPathComponent
            }
            return nil
        }

        var kept: [[String]] = []
        for group in confirmed {
            var ancestorGroups = Set<Int>()
            var ancestors = Set<String>()
            var relativePaths = Set<String>()
            var allNested = true
            for dir in group {
                guard let ancestor = duplicatedAncestor(of: dir) else {
                    allNested = false
                    break
                }
                ancestorGroups.insert(groupOf[ancestor]!)
                ancestors.insert(ancestor)
                relativePaths.insert(String(dir.dropFirst(ancestor.count)))
            }
            let implied = allNested
                && ancestorGroups.count == 1
                && relativePaths.count == 1
                && ancestors.count == group.count
                && confirmed[ancestorGroups.first!].count == group.count
            if !implied {
                kept.append(group)
            }
        }

        return kept
            .map { dirs in
                DuplicateFolderGroup(folders: dirs.map { dir in
                    let info = sigCache[dir]
                    return FolderItem(
                        url: URL(fileURLWithPath: dir),
                        totalSize: info?.size ?? 0,
                        fileCount: info?.count ?? 0
                    )
                })
            }
            .sorted { $0.wastedBytes > $1.wastedBytes }
    }

    private static func hexString(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Streaming SHA-256 of a file, optionally limited to the first `limit` bytes.
    private static func hash(of url: URL, limit: Int?) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        var remaining = limit ?? Int.max
        while remaining > 0 {
            let chunkSize = min(remaining, 1024 * 1024)
            // Pool per chunk: FileHandle.read autoreleases each Data buffer,
            // which would otherwise pin every chunk of every file in memory.
            let bytesRead = autoreleasepool { () -> Int in
                guard let data = try? handle.read(upToCount: chunkSize), !data.isEmpty else { return 0 }
                hasher.update(data: data)
                return data.count
            }
            if bytesRead == 0 { break }
            remaining -= bytesRead
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Rate-limits progress callbacks so UI updates stay cheap.
private struct ThrottledReporter {
    private let callback: @Sendable (ScanProgress) -> Void
    private var lastReport = ContinuousClock.now
    private let interval: Duration = .milliseconds(100)

    init(_ callback: @escaping @Sendable (ScanProgress) -> Void) {
        self.callback = callback
    }

    mutating func report(_ progress: ScanProgress) {
        let now = ContinuousClock.now
        guard now - lastReport >= interval else { return }
        lastReport = now
        callback(progress)
    }
}
