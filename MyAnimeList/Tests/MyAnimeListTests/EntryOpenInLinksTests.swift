//
//  EntryOpenInLinksTests.swift
//  MyAnimeListTests
//
//  Created by Claude Code on behalf of Samuel He on 2026/10/20.
//

import Foundation
import Testing

@testable import DataProvider
@testable import MyAnimeList

@MainActor
struct EntryOpenInLinksTests {
    @Test func testInfuseSeasonLinkTargetsParentSeriesSeason() {
        let url = EntryOpenInLinks.infuseURL(
            type: .season(seasonNumber: 2, parentSeriesID: 209867),
            tmdbID: 420001
        )

        #expect(url?.absoluteString == "infuse://series/209867-2")
    }

    @Test func testKazumiSearchEncodesPunctuationForFormStyleDecoding() {
        let url = EntryOpenInLinks.kazumiURL(query: "BLOOD+ & Re:Zero")

        #expect(url?.absoluteString == "kazumi://search?query=BLOOD%2B%20%26%20Re:Zero")
    }

    @Test func testBilibiliSearchUsesWebFallbackAndEncodesQuery() {
        let query = " 葬送 +&# "
        #expect(
            EntryOpenInLinks.bilibiliURL(query: query)?.absoluteString
                == "https://search.bilibili.com/all?keyword=%E8%91%AC%E9%80%81%20%2B%26%23"
        )
        #expect(EntryOpenInLinks.bilibiliURL(query: " \n ") == nil)

        #if os(iOS)
            #expect(
                EntryOpenInLinks.bilibiliAppURL(query: query)?.absoluteString
                    == "bilibili://search/?keyword=%E8%91%AC%E9%80%81%20%2B%26%23"
            )
            #expect(EntryOpenInLinks.bilibiliAppURL(query: " \n ") == nil)
        #else
            #expect(EntryOpenInLinks.bilibiliAppURL(query: query) == nil)
        #endif
    }

    @Test func testYouTubeSearchEncodesQueryAndVidHubUsesLaunchScheme() {
        let query = "BLOOD+ & Re:Zero"
        #expect(
            EntryOpenInLinks.youtubeURL(query: query)?.absoluteString
                == "https://www.youtube.com/results?search_query=BLOOD%2B%20%26%20Re:Zero"
        )
        #expect(
            EntryOpenInLinks.youtubeAppURL(query: query)?.absoluteString
                == "youtube:///results?search_query=BLOOD%2B%20%26%20Re:Zero"
        )
        #expect(EntryOpenInLinks.youtubeURL(query: " \n ") == nil)
        #expect(EntryOpenInLinks.youtubeAppURL(query: " \n ") == nil)
        #expect(EntryOpenInLinks.vidhubLaunchURL?.absoluteString == "open-vidhub://")
    }

    @Test func testKazumiSearchUsesEncodedChineseSeriesTitle() {
        let series = AnimeEntry(
            name: "Frieren: Beyond Journey's End",
            nameTranslations: ["en-US": "Frieren", "ja-JP": "葬送のフリーレン", "zh-CN": "葬送的芙莉莲"],
            type: .series,
            tmdbID: 209867
        )
        let season = AnimeEntry(
            name: "Season 2",
            nameTranslations: ["zh-CN": "第 2 季"],
            type: .season(seasonNumber: 2, parentSeriesID: 209867),
            tmdbID: 420001
        )
        season.parentSeriesEntry = series

        let links = EntryOpenInLinks(entry: season, homepageURL: nil)

        #expect(
            links.kazumiURL?.absoluteString
                == "kazumi://search?query=%E8%91%AC%E9%80%81%E7%9A%84%E8%8A%99%E8%8E%89%E8%8E%B2"
        )
        #expect(links.url(for: .bilibili) == EntryOpenInLinks.bilibiliURL(query: "葬送的芙莉莲"))
        #expect(links.bilibiliAppURL == EntryOpenInLinks.bilibiliAppURL(query: "葬送的芙莉莲"))
        #expect(links.searchQuery == "葬送的芙莉莲")
        #expect(links.url(for: .vidhub) == EntryOpenInLinks.vidhubLaunchURL)
        #expect(links.url(for: .youtube) == links.youtubeURL)
        #expect(links.youtubeAppURL == EntryOpenInLinks.youtubeAppURL(query: "葬送的芙莉莲"))
    }

    @Test func testSwipeDestinationRawValuesStayStableAndDeviceLocal() {
        #if os(iOS)
            let expectedRawValues = ["ask", "infuse", "vidhub", "kazumi", "youtube", "bilibili"]
        #else
            let expectedRawValues = ["ask", "infuse", "kazumi", "bilibili"]
        #endif
        #expect(EntryOpenInSwipeDestination.allCases.map(\.rawValue) == expectedRawValues)
        #expect(EntryOpenInSwipeDestination(rawValue: "kazumi") == .app(.kazumi))
        #expect(EntryOpenInSwipeDestination(rawValue: "bilibili") == .app(.bilibili))
        #expect(EntryOpenInSwipeDestination(rawValue: "vidhub") == .app(.vidhub))
        #expect(EntryOpenInSwipeDestination(rawValue: "youtube") == .app(.youtube))
        #expect(EntryOpenInSwipeDestination(rawValue: "removedFutureApp") == nil)

        #expect(!String.allPreferenceKeys.contains(.libraryOpenInSwipeDestination))
        #expect(!String.cloudSyncedPreferenceKeys.contains(.libraryOpenInSwipeDestination))

        #if os(iOS)
            #expect(EntryOpenInApp.allCases.contains(.vidhub))
            #expect(EntryOpenInApp.allCases.contains(.youtube))
        #else
            #expect(!EntryOpenInApp.allCases.contains(.vidhub))
            #expect(!EntryOpenInApp.allCases.contains(.youtube))
        #endif
    }

    @Test func testRememberedChoicesAreIndependentPerEntry() {
        let suite = "EntryOpenInLinksTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = LibraryEntryIdentity(entryType: .series, tmdbID: 100)
        let second = LibraryEntryIdentity(entryType: .series, tmdbID: 200)
        let fallback = EntryOpenInSwipeDestination.app(.infuse)

        defaults.set(true, forKey: .libraryOpenInRememberLastChoice)
        #expect(EntryOpenInChoice.swipeDestination(default: fallback, entryID: first, defaults: defaults) == fallback)
        EntryOpenInChoice.recordSuccessfulOpen(.kazumi, entryID: first, defaults: defaults)
        #expect(
            EntryOpenInChoice.swipeDestination(default: fallback, entryID: first, defaults: defaults) == .app(.kazumi)
        )
        #expect(EntryOpenInChoice.swipeDestination(default: fallback, entryID: second, defaults: defaults) == fallback)
        EntryOpenInChoice.recordSuccessfulOpen(.bilibili, entryID: second, defaults: defaults)
        #expect(
            EntryOpenInChoice.swipeDestination(default: fallback, entryID: second, defaults: defaults)
                == .app(.bilibili)
        )
        #expect(
            EntryOpenInChoice.swipeDestination(default: fallback, entryID: first, defaults: defaults) == .app(.kazumi)
        )
        defaults.set(false, forKey: .libraryOpenInRememberLastChoice)
        EntryOpenInChoice.recordSuccessfulOpen(.infuse, entryID: first, defaults: defaults)
        #expect(EntryOpenInChoice.swipeDestination(default: fallback, entryID: first, defaults: defaults) == fallback)
        defaults.set(true, forKey: .libraryOpenInRememberLastChoice)
        #expect(
            EntryOpenInChoice.swipeDestination(default: fallback, entryID: first, defaults: defaults) == .app(.kazumi)
        )
    }
}
