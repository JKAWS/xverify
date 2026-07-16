import SwiftUI

struct LargeFilesView: View {
    @Environment(AppModel.self) private var model
    @State private var sortOrder = [KeyPathComparator(\FileItem.size, order: .reverse)]

    var body: some View {
        @Bindable var model = model

        if model.result.largeFiles.isEmpty {
            ContentUnavailableView(
                model.phase == .scanning ? "Scanning…" : "No large files found",
                systemImage: "externaldrive.badge.checkmark",
                description: Text("Files of at least \(model.largeFileMin.byteString) will appear here.")
            )
        } else {
            Table(
                model.result.largeFiles.sorted(using: sortOrder),
                selection: $model.largeSelection,
                sortOrder: $sortOrder
            ) {
                TableColumn("Name", value: \.name) { item in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                            .resizable()
                            .frame(width: 18, height: 18)
                        Text(item.name)
                            .lineLimit(1)
                    }
                }
                .width(min: 180, ideal: 260)

                TableColumn("Size", value: \.size) { item in
                    Text(item.size.byteString)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .width(min: 70, ideal: 90)

                TableColumn("Modified") { item in
                    Text(item.modified.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "—")
                        .foregroundStyle(.secondary)
                }
                .width(min: 90, ideal: 110)

                TableColumn("Location", value: \.directory) { item in
                    Text(item.directory)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .contextMenu(forSelectionType: FileItem.ID.self) { ids in
                if let item = model.result.largeFiles.first(where: { ids.contains($0.id) }) {
                    Button("Reveal in Finder") { model.reveal(item.url) }
                    Button("Quick Look") { NSWorkspace.shared.open(item.url) }
                }
            } primaryAction: { ids in
                if let item = model.result.largeFiles.first(where: { ids.contains($0.id) }) {
                    model.reveal(item.url)
                }
            }
        }
    }
}
