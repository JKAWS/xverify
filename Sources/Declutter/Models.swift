import Foundation

struct FileItem: Identifiable, Hashable, Sendable {
    let id = UUID()
    let url: URL
    let size: Int64
    let modified: Date?

    var name: String { url.lastPathComponent }
    var directory: String { url.deletingLastPathComponent().path }
}

struct DuplicateGroup: Identifiable, Sendable {
    let id = UUID()
    let files: [FileItem]

    var fileSize: Int64 { files.first?.size ?? 0 }
    /// Space reclaimable by keeping one copy and deleting the rest.
    var wastedBytes: Int64 { fileSize * Int64(max(0, files.count - 1)) }
}

struct FolderItem: Identifiable, Hashable, Sendable {
    let id = UUID()
    let url: URL
    let totalSize: Int64
    let fileCount: Int

    var name: String { url.lastPathComponent }
    var directory: String { url.deletingLastPathComponent().path }
}

struct DuplicateFolderGroup: Identifiable, Sendable {
    let id = UUID()
    let folders: [FolderItem]

    var folderSize: Int64 { folders.first?.totalSize ?? 0 }
    var fileCount: Int { folders.first?.fileCount ?? 0 }
    /// Space reclaimable by keeping one copy and deleting the rest.
    var wastedBytes: Int64 { folderSize * Int64(max(0, folders.count - 1)) }
}

struct ScanProgress: Sendable {
    var stage = ""
    var detail = ""
    var filesScanned = 0
    var bytesSeen: Int64 = 0
    /// Non-nil during the hashing stage, where total work is known.
    var fraction: Double?
}

struct ScanResult: Sendable {
    var largeFiles: [FileItem] = []
    var duplicateGroups: [DuplicateGroup] = []
    var duplicateFolderGroups: [DuplicateFolderGroup] = []
    var filesScanned = 0
    var bytesSeen: Int64 = 0
    var wasCancelled = false

    var wastedBytes: Int64 { duplicateGroups.reduce(0) { $0 + $1.wastedBytes } }
    var folderWastedBytes: Int64 { duplicateFolderGroups.reduce(0) { $0 + $1.wastedBytes } }
}

extension Int64 {
    var byteString: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}
