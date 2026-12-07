//
//  DriftSavedView.swift
//  Drift — bookmarks and recent places.
//

import SwiftUI

struct DriftSavedView: View {
    @ObservedObject private var engine = DriftEngine.shared
    var onPick: (DriftPlace) -> Void

    @State private var renaming: DriftPlace?
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Saved places") {
                    if engine.bookmarks.isEmpty {
                        Text("Tap the ☆ on any place to save it here.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(engine.bookmarks) { place in
                        row(place)
                            .swipeActions(edge: .leading) {
                                Button("Rename") {
                                    newName = place.name
                                    renaming = place
                                }
                                .tint(.orange)
                            }
                    }
                    .onDelete { engine.deleteBookmarks(at: $0) }
                }

                Section {
                    if engine.history.isEmpty {
                        Text("Places you teleport to show up here.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(engine.history) { place in
                        row(place)
                    }
                } header: {
                    HStack {
                        Text("Recent")
                        Spacer()
                        if !engine.history.isEmpty {
                            Button("Clear") { engine.clearHistory() }
                                .font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("Places")
            .alert("Rename place", isPresented: Binding(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            )) {
                TextField("Name", text: $newName)
                Button("Save") {
                    if let renaming { engine.renameBookmark(renaming, to: newName) }
                    renaming = nil
                }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
        }
    }

    private func row(_ place: DriftPlace) -> some View {
        HStack {
            Button {
                onPick(place)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name).foregroundStyle(.primary)
                    Text(place.coordinateText)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                engine.teleport(to: place)
            } label: {
                Image(systemName: "location.fill")
                    .padding(8)
                    .background(.blue.opacity(0.15), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.blue)
            .accessibilityLabel("Teleport to \(place.name)")
        }
    }
}
