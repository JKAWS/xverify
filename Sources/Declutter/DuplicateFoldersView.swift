import SwiftUI

struct DuplicateFoldersView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.result.duplicateFolderGroups.isEmpty {
            ContentUnavailableView(
                model.phase == .scanning ? "Scanning…" : "No duplicate folders found",
                systemImage: "folder.badge.minus",
                description: Text("Folders whose entire contents are identical will appear here.")
            )
        } else {
            List {
                Section {
                    HStack {
                        Text("\(model.result.duplicateFolderGroups.count) groups · \(model.result.folderWastedBytes.byteString) reclaimable by keeping one copy of each")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Auto-Select Copies") {
                            model.autoSelectDuplicateFolders()
                        }
                        .help("In each group, select every folder except the first")
                    }
                    .padding(.vertical, 2)
                }

                ForEach(model.result.duplicateFolderGroups) { group in
                    Section {
                        ForEach(group.folders) { folder in
                            DuplicateFolderRow(folder: folder)
                        }
                    } header: {
                        HStack {
                            Text("\(group.folders.count) copies · \(group.fileCount) files · \(group.folderSize.byteString) each")
                            Spacer()
                            Text("\(group.wastedBytes.byteString) wasted")
                                .foregroundStyle(.orange)
                        }
                        .font(.caption.weight(.medium))
                    }
                }
            }
            .listStyle(.inset)
        }
    }
}

private struct DuplicateFolderRow: View {
    @Environment(AppModel.self) private var model
    let folder: FolderItem

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { model.folderSelection.contains(folder.id) },
                set: { selected in
                    if selected {
                        model.folderSelection.insert(folder.id)
                    } else {
                        model.folderSelection.remove(folder.id)
                    }
                }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)

            Image(nsImage: NSWorkspace.shared.icon(forFile: folder.url.path))
                .resizable()
                .frame(width: 18, height: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(folder.name)
                    .lineLimit(1)
                Text(folder.directory)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Text("\(folder.fileCount) files")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button {
                model.reveal(folder.url)
            } label: {
                Image(systemName: "magnifyingglass.circle")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Reveal in Finder")
        }
        .padding(.vertical, 1)
    }
}
