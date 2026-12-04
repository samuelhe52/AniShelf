//
//  SearchAddCategoryPicker.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/11/13.
//

import SwiftUI

/// Regular and batch search edit the same session-owned destinations.
struct SearchAddCategoryPicker: View {
    @Environment(LibraryStore.self) private var store
    @Binding var categoryIDs: Set<LibraryCategory.ID>

    #if os(macOS)
        @State private var isShowingCategories = false
    #endif

    var body: some View {
        if store.categoriesEnabled {
            let names = store.categories.compactMap { categoryIDs.contains($0.id) ? $0.name : nil }
            categoryControl(selectedNames: names)
                .buttonStyle(.glass)
                .accessibilityLabel("Add to Categories")
                .accessibilityValue(
                    names.isEmpty
                        ? Text("No Category")
                        : Text(verbatim: names.formatted(.list(type: .and, width: .narrow)))
                )
        }
    }

    @ViewBuilder
    private func categoryControl(selectedNames: [String]) -> some View {
        #if os(macOS)
            // Native Mac menus close on selection. Checkboxes in a popover stay interactive.
            Button {
                isShowingCategories.toggle()
            } label: {
                controlLabel(selectedNames: selectedNames)
            }
            .popover(isPresented: $isShowingCategories, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    if !store.categories.isEmpty {
                        ViewThatFits(in: .vertical) {
                            categoryCheckboxes
                            ScrollView { categoryCheckboxes }
                        }
                        .frame(maxHeight: 260)
                        Divider()
                    }
                    Button("Clear") { categoryIDs = [] }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(selectedNames.isEmpty)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(12)
                .frame(maxWidth: 240, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
            }
        #else
            Menu {
                Button("No Category") { categoryIDs = [] }
                    .disabled(selectedNames.isEmpty)
                    .keepsMenuPresentedAfterAction()
                Section {
                    ForEach(store.categories) { category in
                        categoryToggle(category)
                            .keepsMenuPresentedAfterAction()
                    }
                }
            } label: {
                controlLabel(selectedNames: selectedNames)
            }
            .menuOrder(.fixed)
        #endif
    }

    private func controlLabel(selectedNames: [String]) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "folder")
            switch selectedNames.count {
            case 0: Text("No Category")
            case 1: Text(verbatim: selectedNames[0])
            default: Text("\(selectedNames.count) Categories")
            }
            Image(systemName: "chevron.down")
                .font(.caption2.weight(.semibold))
        }
        .lineLimit(1)
    }

    private func categoryToggle(_ category: LibraryCategory) -> some View {
        Toggle(
            isOn: Binding(
                get: { categoryIDs.contains(category.id) },
                set: { isSelected in
                    if isSelected {
                        categoryIDs.insert(category.id)
                    } else {
                        categoryIDs.remove(category.id)
                    }
                }
            )
        ) {
            Text(verbatim: category.name)
        }
    }

    #if os(macOS)
        private var categoryCheckboxes: some View {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(store.categories) { category in
                    categoryToggle(category)
                        .toggleStyle(.checkbox)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    #endif
}
