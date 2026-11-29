import Foundation
import UIKit

struct LoaderReport: Equatable{
    var loads = 0
    var remoteLoads = 0
    var waitedSeconds: TimeInterval = 0
    var elapsedSeconds: TimeInterval = 0
    var hits = 0
    var offlineFallbacks = 0
    var decodedEntries = 0
    var compressedEntries = 0
    var memoryBytes: Int?

    var waitedText: String{
        String(format: "%.1f с", waitedSeconds)
    }

    var elapsedText: String{
        String(format: "%.1f с", elapsedSeconds)
    }

    var memoryText: String{
        guard let memoryBytes else{
            return "невідомо"
        }
        return String(format: "%.1f МБ", Double(memoryBytes) / 1024 / 1024)
    }
}

protocol ImageLoading: Sendable{
    func image(for message: ChatMessage) async -> UIImage
    func cachedImage(for message: ChatMessage) async -> UIImage?
    func report() async -> LoaderReport
}
