import SwiftUI
import Observation

enum SidebarSection: String, CaseIterable, Identifiable {
    case largeFiles = "Large Files"
    case duplicates = "Duplicate Files"
    case duplicateFolders = "Duplicate Folders"
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .largeFiles: "externaldrive.badge.exclamationmark"
        case .duplicates: "doc.on.doc"
        case .duplicateFolders: "folder.badge.minus"
        }
    }
}

enum ScanPhase: Equatable {
    case idle
    case scanning
    case finished
}

@MainActor
@Observable
final class AppModel {
    var rootURL = FileManager.default.homeDirectoryForCurrentUser
    var phase = ScanPhase.idle
    var progress = ScanProgress()
    var result = ScanResult()

    var section = SidebarSection.largeFiles
    var largeSelection = Set<FileItem.ID>()
    var duplicateSelection = Set<FileItem.ID>()
    var folderSelection = Set<FolderItem.ID>()

    var largeFileMin: Int64 = 100 * 1024 * 1024
    var duplicateMin: Int64 = 1024 * 1024

    var trashedBytes: Int64 = 0
    var lastError: String?

    private var scanTask: Task<Void, Never>?

    static let largeFileMinChoices: [Int64] = [
        50 * 1024 * 1024, 100 * 1024 * 1024, 250 * 1024 * 1024,
        500 * 1024 * 1024, 1024 * 1024 * 1024,
    ]
    static let duplicateMinChoices: [Int64] = [
        64 * 1024, 1024 * 1024, 10 * 1024 * 1024, 100 * 1024 * 1024,
    ]

    // MARK: - Scanning

    func startScan() {
        guard phase != .scanning else { return }
        phase = .scanning
        progress = ScanProgress(stage: "Scanning files…")
        result = ScanResult()
        largeSelection.removeAll()
        duplicateSelection.removeAll()
        folderSelection.removeAll()

        let root = rootURL
        let largeMin = largeFileMin
        let dupMin = duplicateMin

        scanTask = Task {
            let result = await ScanEngine.scan(
                root: root,
                largeFileMin: largeMin,
                duplicateMin: dupMin,
                progress: { snapshot in
                    Task { @MainActor [weak self] in
                        self?.progress = snapshot
                    }
                }
            )
            self.result = result
            self.phase = .finished
        }
    }

    func cancelScan() {
        scanTask?.cancel()
    }

    // MARK: - Selection helpers

    var selectedItems: [FileItem] {
        switch section {
        case .largeFiles:
            result.largeFiles.filter { largeSelection.contains($0.id) }
        case .duplicates:
            result.duplicateGroups.flatMap(\.files).filter { duplicateSelection.contains($0.id) }
        case .duplicateFolders:
            []
        }
    }

    var selectedFolders: [FolderItem] {
        guard section == .duplicateFolders else { return [] }
        return result.duplicateFolderGroups.flatMap(\.folders).filter { folderSelection.contains($0.id) }
    }

    var selectedCount: Int {
        section == .duplicateFolders ? selectedFolders.count : selectedItems.count
    }

    var selectedBytes: Int64 {
        section == .duplicateFolders
            ? selectedFolders.reduce(0) { $0 + $1.totalSize }
            : selectedItems.reduce(0) { $0 + $1.size }
    }

    /// In every duplicate group, select all copies except the first.
    func autoSelectDuplicates() {
        duplicateSelection = Set(result.duplicateGroups.flatMap { $0.files.dropFirst().map(\.id) })
    }

    /// In every duplicate folder group, select all copies except the first.
    func autoSelectDuplicateFolders() {
        folderSelection = Set(result.duplicateFolderGroups.flatMap { $0.folders.dropFirst().map(\.id) })
    }

    // MARK: - Actions

    func trashSelected() {
        var failures = 0
        var trashedIDs = Set<FileItem.ID>()
        var trashedFolderPaths: [String] = []

        for item in selectedItems {
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                trashedIDs.insert(item.id)
                trashedBytes += item.size
            } catch {
                failures += 1
            }
        }
        for folder in selectedFolders {
            do {
                try FileManager.default.trashItem(at: folder.url, resultingItemURL: nil)
                trashedFolderPaths.append(folder.url.path)
                trashedBytes += folder.totalSize
            } catch {
                failures += 1
            }
        }

        // A trashed folder also removes every result that lived inside it.
        func isGone(_ url: URL) -> Bool {
            let path = url.path
            return trashedFolderPaths.contains { path == $0 || path.hasPrefix($0 + "/") }
        }

        result.largeFiles.removeAll { trashedIDs.contains($0.id) || isGone($0.url) }
        result.duplicateGroups = result.duplicateGroups.compactMap { group in
            let remaining = group.files.filter { !trashedIDs.contains($0.id) && !isGone($0.url) }
            return remaining.count > 1 ? DuplicateGroup(files: remaining) : nil
        }
        result.duplicateFolderGroups = result.duplicateFolderGroups.compactMap { group in
            let remaining = group.folders.filter { !isGone($0.url) }
            return remaining.count > 1 ? DuplicateFolderGroup(folders: remaining) : nil
        }
        largeSelection.subtract(trashedIDs)
        duplicateSelection.subtract(trashedIDs)
        let remainingFolderIDs = Set(result.duplicateFolderGroups.flatMap { $0.folders.map(\.id) })
        folderSelection.formIntersection(remainingFolderIDs)

        lastError = failures > 0 ? "\(failures) item(s) could not be moved to the Trash." : nil
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
