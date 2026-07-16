import SwiftUI

struct DuplicatesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.result.duplicateGroups.isEmpty {
            ContentUnavailableView(
                model.phase == .scanning ? "Scanning…" : "No duplicates found",
                systemImage: "doc.on.doc",
                description: Text("Groups of identical files of at least \(model.duplicateMin.byteString) will appear here.")
            )
        } else {
            List {
                Section {
                    HStack {
                        Text("\(model.result.duplicateGroups.count) groups · \(model.result.wastedBytes.byteString) reclaimable by keeping one copy of each")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Auto-Select Copies") {
                            model.autoSelectDuplicates()
                        }
                        .help("In each group, select every file except the first")
                    }
                    .padding(.vertical, 2)
                }

                ForEach(model.result.duplicateGroups) { group in
                    Section {
                        ForEach(group.files) { file in
                            DuplicateRow(file: file)
                        }
                    } header: {
                        HStack {
                            Text("\(group.files.count) copies · \(group.fileSize.byteString) each")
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

private struct DuplicateRow: View {
    @Environment(AppModel.self) private var model
    let file: FileItem

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { model.duplicateSelection.contains(file.id) },
                set: { selected in
                    if selected {
                        model.duplicateSelection.insert(file.id)
                    } else {
                        model.duplicateSelection.remove(file.id)
                    }
                }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)

            Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path))
                .resizable()
                .frame(width: 18, height: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(file.name)
                    .lineLimit(1)
                Text(file.directory)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Button {
                model.reveal(file.url)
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
