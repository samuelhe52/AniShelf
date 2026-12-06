//
//  Kingfisher+Extensions.swift
//  MyAnimeList
//
//  Created by Samuel He on 2025/6/29.
//

import Foundation
import Kingfisher

extension StorageExpiration {
    /// 90 days.
    static let longTerm: StorageExpiration = .days(90)
    /// 1 day.
    static let shortTerm: StorageExpiration = .days(1)
    /// 180 seconds.
    static let transient: StorageExpiration = .seconds(180)

    /// Whether entries kept this long count as library images.
    var isLongTerm: Bool {
        switch self {
        case .never: true
        case .days(let days): days >= 90
        default: false
        }
    }
}

extension DefaultCacheSerializer {
    /// Writes the image cache. Kingfisher's default JPEG quality of 1.0 made downsampled
    /// cache files larger than the TMDb files they came from; 0.8 is about a third of the
    /// size with no visible difference. PNG images stay PNG.
    static let library: DefaultCacheSerializer = {
        var serializer = DefaultCacheSerializer()
        serializer.compressionQuality = 0.8
        return serializer
    }()
}
