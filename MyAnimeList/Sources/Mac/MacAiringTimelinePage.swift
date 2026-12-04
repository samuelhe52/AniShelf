//
//  MacAiringTimelinePage.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/5.
//

#if os(macOS)
    import DataProvider
    import SwiftUI

    struct MacAiringTimelinePage: View {
        let openEntry: (AnimeEntry) -> Void

        var body: some View {
            AiringTimelinePage(openEntry: openEntry)
        }
    }
#endif
