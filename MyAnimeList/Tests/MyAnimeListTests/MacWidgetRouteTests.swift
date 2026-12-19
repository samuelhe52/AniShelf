//
//  MacWidgetRouteTests.swift
//  AniShelf
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/12/13.
//

#if os(macOS)
    import DataProvider
    import Foundation
    import Testing

    @testable import MyAnimeList

    @MainActor
    struct MacWidgetRouteTests {
        @Test func clickingTheAutomaticallySelectedRowWinsOverALateWidgetResult() {
            let selection = AiringTimelineSelection()
            let requested = row(series: 1)
            let request = request(for: requested)
            selection.widgetRequest = request
            let automatic = row(series: 2)
            selection.rowID = automatic.id
            selection.select(automatic.id)

            selection.finishWidgetRequest(request, row: requested) { Issue.record("Unexpected entry fallback") }

            #expect(selection.rowID == automatic.id)
            #expect(selection.scrollRequest == nil)
        }

        @Test func aNewClickOnTheSameWidgetSupersedesTheFirstRequestsFallback() {
            let selection = AiringTimelineSelection()
            let requested = row(series: 1)
            let first = request(for: requested)
            let second = request(for: requested)
            selection.widgetRequest = first
            selection.widgetRequest = second
            selection.finishWidgetRequest(first, row: nil) { Issue.record("An old request opened its entry") }

            // An automatic selection during loading is not a user click.
            selection.rowID = row(series: 2).id
            selection.finishWidgetRequest(second, row: requested) { Issue.record("Unexpected entry fallback") }

            #expect(selection.rowID == requested.id)
            #expect(selection.scrollRequest?.episode == requested.id)
        }

        private func row(series: Int) -> AiringTimelineRow {
            AiringTimelineRow(
                seriesID: series, entryID: LibraryEntryIdentity(entryType: .series, tmdbID: series),
                day: Date(timeIntervalSince1970: 1_800_000_000), episode: nil, kind: .expected(nil)
            )
        }

        private func request(for row: AiringTimelineRow) -> WidgetRouteCoordinator.Request {
            let episode = WidgetRoute.Episode(
                entryID: row.entryID.rawID, seriesID: row.seriesID, seasonNumber: nil, episodeNumber: nil
            )
            return .init(route: .episode(episode), target: "library")
        }
    }
#endif
