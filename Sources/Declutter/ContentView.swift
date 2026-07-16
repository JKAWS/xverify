import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var showTrashConfirm = false
    @State private var showSettings = false

    var body: some View {
        @Bindable var model = model

        NavigationSplitView {
            List(SidebarSection.allCases, selection: $model.section) { section in
                Label {
                    HStack {
                        Text(section.rawValue)
                        Spacer()
                        Text(badge(for: section))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                } icon: {
                    Image(systemName: section.symbol)
                }
                .tag(section)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            detailView
                .navigationTitle("Declutter")
                .navigationSubtitle(model.rootURL.path)
        }
        .toolbar { toolbarContent }
        .safeAreaInset(edge: .bottom) { statusBar }
        .confirmationDialog(
            "Move \(model.selectedCount) item(s) (\(model.selectedBytes.byteString)) to the Trash?",
            isPresented: $showTrashConfirm
        ) {
            Button("Move to Trash", role: .destructive) { model.trashSelected() }
        } message: {
            Text("Files can be restored from the Trash.")
        }
        .alert("Some files couldn’t be trashed", isPresented: .init(
            get: { model.lastError != nil },
            set: { if !$0 { model.lastError = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(model.lastError ?? "")
        }
    }

    @ViewBuilder
    private var detailView: some View {
        if model.phase == .idle {
            emptyState
        } else {
            switch model.section {
            case .largeFiles: LargeFilesView()
            case .duplicates: DuplicatesView()
            case .duplicateFolders: DuplicateFoldersView()
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "internaldrive")
                .font(.system(size: 56))
                .foregroundStyle(
                    LinearGradient(colors: [.blue, .cyan], startPoint: .top, endPoint: .bottom)
                )
            Text("Reclaim disk space")
                .font(.title2.weight(.semibold))
            Text("Scan a folder to find duplicate files and unusually large files,\nthen review and move them to the Trash.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button {
                model.startScan()
            } label: {
                Label("Scan \(model.rootURL.lastPathComponent)", systemImage: "magnifyingglass")
                    .padding(.horizontal, 8)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup {
            Button {
                chooseFolder()
            } label: {
                Label("Choose Folder", systemImage: "folder")
            }
            .help("Choose the folder to scan")
            .disabled(model.phase == .scanning)

            Button {
                showSettings.toggle()
            } label: {
                Label("Thresholds", systemImage: "slider.horizontal.3")
            }
            .help("Adjust size thresholds")
            .popover(isPresented: $showSettings) { settingsPopover }
            .disabled(model.phase == .scanning)

            if model.phase == .scanning {
                Button(role: .cancel) {
                    model.cancelScan()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
            } else {
                Button {
                    model.startScan()
                } label: {
                    Label("Scan", systemImage: "magnifyingglass")
                }
                .help("Scan \(model.rootURL.path)")
            }

            Button(role: .destructive) {
                showTrashConfirm = true
            } label: {
                Label("Move to Trash", systemImage: "trash")
            }
            .help("Move selected items to the Trash")
            .disabled(model.selectedCount == 0)
        }
    }

    private var settingsPopover: some View {
        @Bindable var model = model
        return Form {
            Picker("Large file minimum", selection: $model.largeFileMin) {
                ForEach(AppModel.largeFileMinChoices, id: \.self) { size in
                    Text(size.byteString).tag(size)
                }
            }
            Picker("Duplicate minimum", selection: $model.duplicateMin) {
                ForEach(AppModel.duplicateMinChoices, id: \.self) { size in
                    Text(size.byteString).tag(size)
                }
            }
            Text("Applies to the next scan.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 320)
    }

    @ViewBuilder
    private var statusBar: some View {
        if model.phase != .idle {
            HStack(spacing: 12) {
                if model.phase == .scanning {
                    if let fraction = model.progress.fraction {
                        ProgressView(value: fraction)
                            .frame(width: 160)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.progress.stage)
                            .font(.caption.weight(.medium))
                        Text(model.progress.detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Text("\(model.progress.filesScanned.formatted()) files · \(model.progress.bytesSeen.byteString)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Image(systemName: model.result.wasCancelled ? "exclamationmark.circle" : "checkmark.circle.fill")
                        .foregroundStyle(model.result.wasCancelled ? .orange : .green)
                    Text(summaryText)
                        .font(.caption)
                    Spacer()
                    if model.trashedBytes > 0 {
                        Text("Reclaimed \(model.trashedBytes.byteString)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private var summaryText: String {
        let r = model.result
        var text = "\(r.filesScanned.formatted()) files scanned (\(r.bytesSeen.byteString))"
        text += " · \(r.largeFiles.count) large files"
        text += " · \(r.duplicateGroups.count) duplicate groups (\(r.wastedBytes.byteString) reclaimable)"
        text += " · \(r.duplicateFolderGroups.count) duplicate folders (\(r.folderWastedBytes.byteString) reclaimable)"
        if r.wasCancelled { text += " · scan stopped early" }
        return text
    }

    private func badge(for section: SidebarSection) -> String {
        guard model.phase == .finished else { return "" }
        switch section {
        case .largeFiles: return "\(model.result.largeFiles.count)"
        case .duplicates: return "\(model.result.duplicateGroups.count)"
        case .duplicateFolders: return "\(model.result.duplicateFolderGroups.count)"
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = model.rootURL
        panel.prompt = "Select"
        if panel.runModal() == .OK, let url = panel.url {
            model.rootURL = url
        }
    }
}
