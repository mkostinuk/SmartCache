import Foundation
import UIKit

struct LoadedPhoto: Sendable{
    let image: UIImage
    let seconds: TimeInterval
    let usedFallback: Bool
}

enum PhotoSource{
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.timeoutIntervalForRequest = 12
        return URLSession(configuration: configuration)
    }()

    private static let localFolder: URL = {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DemoPhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func prepareLocalPhotos(){
        for message in Conversation.messages where !message.isRemote{
            let url = localFile(for: message)
            guard !FileManager.default.fileExists(atPath: url.path) else{
                continue
            }
            let image = Conversation.drawPlaceholder(for: message)
            try? image.jpegData(compressionQuality: 0.9)?.write(to: url)
        }
    }

    static func load(_ message: ChatMessage) async -> LoadedPhoto{
        let clock = ContinuousClock()
        let start = clock.now

        if message.isRemote{
            if let image = await downloadRemote(message){
                return LoadedPhoto(image: image, seconds: elapsed(since: start, clock), usedFallback: false)
            }
            try? await Task.sleep(for: .milliseconds(250))
            let image = Conversation.drawPlaceholder(for: message).preparingForDisplay() ?? UIImage()
            return LoadedPhoto(image: image, seconds: elapsed(since: start, clock), usedFallback: true)
        }

        let image = readLocal(message)
        return LoadedPhoto(image: image, seconds: elapsed(since: start, clock), usedFallback: false)
    }

    private static func downloadRemote(_ message: ChatMessage) async -> UIImage?{
        let url = Conversation.remoteURL(for: message)
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let image = UIImage(data: data) else{
            return nil
        }
        return image.preparingForDisplay() ?? image
    }

    private static func readLocal(_ message: ChatMessage) -> UIImage{
        guard let data = try? Data(contentsOf: localFile(for: message)),
              let image = UIImage(data: data) else{
            return Conversation.drawPlaceholder(for: message)
        }
        return image.preparingForDisplay() ?? image
    }

    private static func localFile(for message: ChatMessage) -> URL{
        localFolder.appendingPathComponent("local-\(message.photoID).jpg")
    }

    private static func elapsed(since start: ContinuousClock.Instant, _ clock: ContinuousClock) -> TimeInterval{
        let duration = clock.now - start
        return Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }
}
