import FloridaKit
import SwiftUI

#if DEBUG
enum LaterOrganizationFixture {
    static func items(now: Date) -> [LaterItem] {
        func story(_ id: String, _ title: String, _ site: String, _ minutes: Int,
                   _ labels: [String], daysAgo: Double, status: LaterItem.Status) -> LaterItem {
            let url = "https://example.com/\(id)"
            let date = now.addingTimeInterval(-daysAgo * 86400)
            return LaterItem(id: id, url: url, canonicalUrl: url, title: title, site: site, kind: .article,
                             estMinutes: minutes, savedAt: date, readAt: status == .read ? date : nil,
                             archivedAt: status == .archived ? date : nil, source: .share, updatedAt: now,
                             contentVersion: id == "test-story" ? "sample" : nil,
                             labels: labels, isFavorite: status != .queue)
        }
        return [
            story("test-story", "Running a language model on a laptop", "Local Models", 8,
                  ["LLM setup optimization"], daysAgo: 0, status: .queue),
            story("test-read", "What makes a good explanation?", "Open Questions", 12,
                  ["Philosophy", "Science"], daysAgo: 8, status: .read),
            story("test-archive", "How to think about the cost of compute", "The Ledger", 6,
                  ["Finance", "AI"], daysAgo: 35, status: .archived),
            story("test-extra", "Tuning the memory budget for inference", "Systems Notes", 5,
                  ["AI", "LLM setup optimization"], daysAgo: 2, status: .read),
        ]
    }
}
#endif

struct LaterScope {
    var status: LaterItem.Status = .queue
    var label: String?
    var favoritesOnly = false
    var query = ""
    var filtered: Bool {
        label != nil || favoritesOnly || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func items(in later: LaterPresentation) -> [LaterItem] {
        later.items(in: status, label: label, favoritesOnly: favoritesOnly, query: query)
    }
}

struct LaterFilters: View {
    @Binding var scope: LaterScope
    let labels: [String]
    @FocusState private var searching: Bool
    #if os(iOS)
    private let targetHeight: CGFloat = 44
    #else
    private let targetHeight: CGFloat = 22
    #endif

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search titles and labels", text: $scope.query)
                    .textFieldStyle(.plain)
                    .focused($searching)
                    #if os(iOS)
                    .submitLabel(.search)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("later-search")
                if !scope.query.isEmpty {
                    Button { scope.query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(minWidth: targetHeight, minHeight: targetHeight)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.leading, 10)
            .frame(minHeight: targetHeight)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            if scope.filtered {
                HStack {
                    Text("Queue, read & archived").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        searching = false
                        scope = LaterScope()
                    } label: {
                        Text("Clear").frame(minHeight: targetHeight)
                    }
                        .accessibilityIdentifier("later-clear")
                }
            } else {
                Picker("Later status", selection: $scope.status) {
                    ForEach(LaterItem.Status.allCases, id: \.self) { value in
                        Text(value.laterDisplayTitle).tag(value)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .accessibilityIdentifier("later-status")
            }
            HStack {
                Button {
                    scope.favoritesOnly.toggle()
                } label: {
                    Label("Favorites", systemImage: scope.favoritesOnly ? "star.fill" : "star")
                        .frame(minHeight: targetHeight)
                }
                .accessibilityAddTraits(scope.favoritesOnly ? .isSelected : [])
                .accessibilityIdentifier("later-favorites")
                Spacer()
                Menu {
                    Button("All labels") { scope.label = nil }
                    Divider()
                    ForEach(labels, id: \.self) { name in
                        Button {
                            scope.label = name
                        } label: {
                            if name == scope.label { Label(name, systemImage: "checkmark") }
                            else { Text(name) }
                        }
                    }
                } label: {
                    Label(scope.label ?? "Labels", systemImage: scope.label == nil ? "tag" : "tag.fill")
                        .frame(minHeight: targetHeight)
                }
                .disabled(labels.isEmpty && scope.label == nil)
                .accessibilityIdentifier("later-filter-label")
            }
        }
        #if os(iOS)
        .buttonStyle(.borderless)
        .font(.subheadline.weight(.medium))
        .controlSize(.large)
        #endif
    }
}

struct LaterStar: View {
    let item: LaterItem
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: item.isFavorite ? "star.fill" : "star")
                .foregroundStyle(item.isFavorite ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                #if os(iOS)
                .frame(width: 44, height: 44)
                #else
                .frame(width: 26, height: 26)
                #endif
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.isFavorite ? "Unfavorite \(item.title)" : "Favorite \(item.title)")
        .accessibilityValue(item.isFavorite ? "Favorite" : "Not favorite")
        .accessibilityIdentifier("later-star-\(item.id)")
    }
}

struct LaterLabelEditor: View {
    private struct Draft: Identifiable {
        let id = UUID()
        var name: String
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let item: LaterItem
    @State private var draft: [Draft]
    @State private var newName = ""
    @State private var errorMessage: String?

    init(item: LaterItem) {
        self.item = item
        _draft = State(initialValue: item.labels.map { Draft(name: $0) })
    }

    var body: some View {
        #if os(iOS)
        NavigationStack {
            form
                .navigationTitle("Edit labels")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { cancel }
                    ToolbarItem(placement: .confirmationAction) { save }
                }
        }
        .presentationDetents([.medium, .large])
        #else
        VStack {
            Text("Edit labels").font(.headline)
            form
            HStack {
                Spacer()
                cancel.keyboardShortcut(.cancelAction)
                save.keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 410, height: 420)
        #endif
    }

    private var form: some View {
        let suggestions = model.later.labels.filter { name in
            !draft.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        }
        return Form {
            Section {
                ForEach($draft) { $entry in
                    let id = entry.id
                    HStack {
                        TextField("Label", text: $entry.name)
                            .labelsHidden()
                        Button {
                            draft.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                                #if os(iOS)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                                #endif
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(entry.name)")
                    }
                }
                HStack {
                    TextField("New label", text: $newName)
                        .labelsHidden()
                        .onSubmit { add() }
                        .accessibilityIdentifier("later-new-label")
                    Button("Add") { add() }
                        .buttonStyle(.borderless)
                        .disabled(newName.isEmpty)
                }
            } header: {
                Text(item.title).textCase(nil)
            } footer: {
                if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            }
            if !suggestions.isEmpty {
                Section("Existing labels") {
                    ForEach(suggestions, id: \.self) { name in
                        Button { draft.append(Draft(name: name)) } label: {
                            Label(name, systemImage: "plus")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var cancel: some View {
        Button("Cancel", role: .cancel) { dismiss() }
    }

    private func add() {
        guard !newName.isEmpty else { return }
        draft.append(Draft(name: newName))
        newName = ""
    }

    private var save: some View {
        Button("Save") {
            do {
                let names = try LaterLabels.normalized(draft.map(\.name) + (newName.isEmpty ? [] : [newName]))
                if names != item.labels {
                    #if os(iOS)
                    try model.perform { try $0.setLaterLabels(id: item.id, labels: names) }
                    #else
                    if let message = model.writeLater({ try $0.setLaterLabels(id: item.id, labels: names) }) {
                        errorMessage = message
                        return
                    }
                    #endif
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        .accessibilityIdentifier("later-save-labels")
    }
}
