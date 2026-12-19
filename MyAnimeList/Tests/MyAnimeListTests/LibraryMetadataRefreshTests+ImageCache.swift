//
//  LibraryMetadataRefreshTests+ImageCache.swift
//  MyAnimeListTests
//
//  Created by OpenAI Codex on behalf of Samuel He on 2026/7/31.
//

import Foundation
import Kingfisher
import SwiftData
import TMDb
import Testing

@testable import DataProvider
@testable import MyAnimeList

extension LibraryMetadataRefreshTests {
    @Test @MainActor func testLibraryImageCacheBuildsPrefetchTargets() throws {
        let targets = Set(
            LibraryImageCacheService.imagePrefetchTargets(
                posterPath: "/poster.jpg",
                backdropPath: "/backdrop.jpg",
                logoPath: "/logo.png"
            )
        )

        var expected = [
            TMDbImage(path: "/poster.jpg", variant: .posterThumbnail),
            TMDbImage(path: "/backdrop.jpg", variant: .detailBackdrop),
            TMDbImage(path: "/logo.png", variant: .logo)
        ]
        #if !os(macOS)
            // The Gallery's poster; the Mac has no Gallery.
            expected.append(TMDbImage(path: "/poster.jpg", variant: .posterFull))
        #endif
        #expect(targets == Set(expected.compactMap(\.self)))
    }

    @Test @MainActor func testLibraryImageCacheBuildsURLLevelPrefetchWorkItems() throws {
        let posterURL = try #require(URL(string: "https://example.com/poster.jpg"))
        let heroURL = try #require(URL(string: "https://example.com/hero.jpg"))

        let targets = try [
            (posterURL, TMDbImageVariant.posterThumbnail),
            (posterURL, .posterFull),
            (posterURL, .posterThumbnail),
            (heroURL, .backdrop)
        ].map { try #require(TMDbImage(fallbackURL: $0, variant: $1)) }

        let workItems = LibraryImageCacheService.imagePrefetchWorkItems(from: targets)
            .sorted { $0.url.absoluteString < $1.url.absoluteString }

        #expect(
            workItems
                == [
                    .init(url: heroURL, variants: [.backdrop]),
                    .init(url: posterURL, variants: [.posterThumbnail, .posterFull])
                ]
        )
    }

    @Test @MainActor func testLibraryImageCacheCollectsRelatedDetailCacheKeys() throws {
        let entry = AnimeEntry(
            name: "Cache Test",
            type: .series,
            posterPath: "/poster.jpg",
            backdropPath: "/backdrop.jpg",
            tmdbID: 4
        )
        entry.detail = AnimeEntryDetail(
            language: "en",
            title: "Cache Test",
            logoImagePath: "/logo.png",
            characters: [
                AnimeEntryCharacter(
                    id: 1,
                    characterName: "Character",
                    actorName: "Actor",
                    profilePath: "/character.jpg"
                )
            ],
            staff: [
                AnimeEntryStaff(
                    id: 10,
                    name: "Director",
                    role: "Director",
                    profilePath: "/staff.jpg"
                )
            ],
            seasons: [
                AnimeEntrySeasonSummary(
                    id: 2,
                    seasonNumber: 1,
                    title: "Season",
                    posterPath: "/season.jpg"
                )
            ],
            episodes: [
                AnimeEntryEpisodeSummary(
                    id: 3,
                    episodeNumber: 1,
                    title: "Episode",
                    imagePath: "/episode.jpg"
                )
            ]
        )

        let images: [TMDbImage] = try [
            ("w500/poster.jpg", .posterThumbnail),
            ("original/poster.jpg", .posterFull),
            ("w1280/backdrop.jpg", .backdrop),
            ("original/backdrop.jpg", .detailBackdrop),
            ("w500/logo.png", .logo),
            ("w185/character.jpg", .profile),
            ("w185/staff.jpg", .profile),
            ("w500/season.jpg", .posterThumbnail),
            ("w300/episode.jpg", .still)
        ].map { path, variant in
            try #require(
                TMDbImage(fallbackURL: URL(string: "https://image.tmdb.org/t/p/\(path)"), variant: variant)
            )
        }
        let unprocessedKeys = Set(images.map(\.url)).map {
            LibraryImageCacheService.CachedImageKey(url: $0, processorIdentifier: "")
        }

        let sourceKey = LibraryImageCacheService.CachedImageKey(
            sourceURL: try #require(URL(string: "https://image.tmdb.org/t/p/original/poster.jpg"))
        )

        #expect(
            LibraryImageCacheService.relatedCacheKeys(for: entry)
                == Set(images.map(LibraryImageCacheService.CachedImageKey.init(image:)))
                .union(unprocessedKeys)
                .union([sourceKey])
        )
    }

    @Test @MainActor func testLibraryImageCacheCollectsPreviouslySelectedPosterCacheKeys() throws {
        let entry = AnimeEntry(
            name: "Custom Poster Cache Test",
            type: .movie,
            posterPath: "/default.jpg",
            customPosterPath: "/custom.jpg",
            tmdbID: 5,
            usingCustomPoster: true
        )

        #expect(
            Set(LibraryImageCacheService.relatedCacheKeys(for: entry).map(\.url))
                == Set([
                    URL(string: "https://image.tmdb.org/t/p/original/default.jpg")!,
                    URL(string: "https://image.tmdb.org/t/p/w500/default.jpg")!,
                    URL(string: "https://image.tmdb.org/t/p/original/custom.jpg")!,
                    URL(string: "https://image.tmdb.org/t/p/w500/custom.jpg")!
                ])
        )
    }

    /// Search results write the library's thumbnail entry with a one-day expiry.
    @Test func testLibraryImageCachePromotesSearchThumbnailToLongTerm() async throws {
        let cache = ImageCache(name: "thumbnail-promotion-tests-\(UUID().uuidString)")
        defer { cache.clearDiskCache() }
        let thumbnail = try #require(TMDbImage(path: "/poster.jpg", variant: .posterThumbnail))
        let key = thumbnail.url.cacheKey
        let processorID = thumbnail.processor.identifier
        try await cache.storeToDisk(
            TestImageData.jpeg, forKey: key, processorIdentifier: processorID, expiration: .shortTerm)

        let promoted = await LibraryImageCacheService.promoteCachedImage(
            forKey: key, processor: thumbnail.processor, in: cache)

        let expiry = try await Self.diskExpiry(in: cache, key: key, processorIdentifier: processorID)
        #expect(promoted)
        #expect(expiry > Self.longTermFloor)
    }

    /// A library view renews what it reads to the library's expiry; a search row never shortens it.
    @Test func testLibraryImageViewRenewsDiskExpiryToLongTerm() {
        func renewal(_ expiration: StorageExpiration) -> ExpirationExtending {
            KingfisherParsedOptionsInfo(
                KFImageView.displayOptions(processor: nil, cacheOriginalImage: false, diskCacheExpiration: expiration)
            ).diskCacheAccessExtendingExpiration
        }

        guard case .expirationTime(.days(90)) = renewal(.longTerm) else {
            Issue.record("Long-term views should renew to 90 days, got \(renewal(.longTerm))")
            return
        }
        guard case .cacheTime = renewal(.shortTerm) else {
            Issue.record("Short-term views should keep the entry's expiry, got \(renewal(.shortTerm))")
            return
        }
    }

    /// A search row puts a library thumbnail in memory; the library row then shows it without a
    /// disk read, which is what would otherwise renew its one-day file.
    @Test @MainActor func testLibraryImageViewRenewsDiskEntryOnMemoryHit() async throws {
        let cache = ImageCache(name: "memory-hit-renewal-tests-\(UUID().uuidString)")
        defer { cache.clearDiskCache() }
        let thumbnail = try #require(TMDbImage(path: "/memory-hit.jpg", variant: .posterThumbnail))
        let key = thumbnail.url.cacheKey
        let processorID = thumbnail.processor.identifier
        try await cache.storeToDisk(
            TestImageData.jpeg, forKey: key, processorIdentifier: processorID, expiration: .shortTerm)

        await KFImageView.renewDiskEntryAfterMemoryHit(
            url: thumbnail.url, processor: thumbnail.processor, expiration: .longTerm, in: cache)

        let expiry = try await Self.diskExpiry(in: cache, key: key, processorIdentifier: processorID)
        #expect(expiry > Self.longTermFloor)
    }

    private static var longTermFloor: Date { .now.addingTimeInterval(30 * 24 * 60 * 60) }

    /// The entry's expiry, waiting briefly for a renewal: Kingfisher writes it on its own queue
    /// after the read returns.
    private static func diskExpiry(in cache: ImageCache, key: String, processorIdentifier: String) async throws
        -> Date
    {
        let path = cache.cachePath(forKey: key, processorIdentifier: processorIdentifier)
        var expiry = Date.distantPast
        for _ in 0..<50 where expiry <= longTermFloor {
            try await Task.sleep(for: .milliseconds(20))
            expiry = try #require(FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date)
        }
        return expiry
    }
}
