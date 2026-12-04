//
//  SearchAddCategorySelection.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/11/13.
//

import Foundation

enum SearchAddCategoryDefault: String, CaseIterable {
    case noCategory
    case currentCategory

    var title: LocalizedStringResource {
        switch self {
        case .noCategory: "No Category"
        case .currentCategory: "Current Category"
        }
    }
}

/// A search session owns its destinations independently of later window or preference changes.
struct SearchAddCategorySelection {
    var categoryIDs: Set<LibraryCategory.ID>

    init(defaultRule: SearchAddCategoryDefault, currentCategoryID: LibraryCategory.ID?) {
        if defaultRule == .currentCategory, let currentCategoryID {
            categoryIDs = [currentCategoryID]
        } else {
            categoryIDs = []
        }
    }
}
