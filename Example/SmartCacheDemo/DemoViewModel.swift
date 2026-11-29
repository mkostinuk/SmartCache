import SwiftUI
import UIKit

@MainActor
@Observable
final class DemoViewModel{
    enum Mode: String, CaseIterable, Identifiable{
        case nsCache = "NSCache"
        case smart = "SmartCache"
        case smartCompressing = "+ стиснення"

        var id: String{
            rawValue
        }

        var explanation: String{
            switch self{
            case .nsCache:
                "Стандартний кеш із тим самим бюджетом. Скільки коштувало завантажити фото, він не знає."
            case .smart:
                "GDSF: тримає те, що дорого дістати знову, першими віддає дешеві локальні."
            case .smartCompressing:
                "Те саме плюс рівень стиснення: замість викидання фото лишається в пам'яті як JPEG."
            }
        }
    }

    static let memoryLimit = 8 * 1024 * 1024
    static let passes = 3

    var mode: Mode = .nsCache
    var report = LoaderReport()
    var images: [Int: UIImage] = [:]
    var isRunning = false
    var progress: Double = 0
    var hasRun = false

    private var loader: any ImageLoading = NSCacheLoader(memoryLimit: DemoViewModel.memoryLimit)

    func select(_ mode: Mode){
        self.mode = mode
        reset()
    }

    func reset(){
        loader = makeLoader()
        report = LoaderReport()
        images = [:]
        progress = 0
        hasRun = false
    }

    func run() async{
        reset()
        isRunning = true

        PhotoSource.prepareLocalPhotos()

        let total = Double(Self.passes * Conversation.messages.count)
        var done = 0.0
        let clock = ContinuousClock()
        let start = clock.now

        for pass in 0..<Self.passes{
            let order = pass.isMultiple(of: 2) ? Conversation.messages : Conversation.messages.reversed().map{ $0 }
            for message in order{
                _ = await loader.image(for: message)
                done += 1
                progress = done / total
            }
        }

        let spent = clock.now - start
        report = await loader.report()
        report.elapsedSeconds = Double(spent.components.seconds)
            + Double(spent.components.attoseconds) / 1e18
        await refreshThread()
        hasRun = true
        isRunning = false
    }

    private func makeLoader() -> any ImageLoading{
        switch mode{
        case .nsCache:
            NSCacheLoader(memoryLimit: Self.memoryLimit)
        case .smart:
            SmartCacheLoader(memoryLimit: Self.memoryLimit, compressing: false)
        case .smartCompressing:
            SmartCacheLoader(memoryLimit: Self.memoryLimit, compressing: true)
        }
    }

    private func refreshThread() async{
        var found: [Int: UIImage] = [:]
        for message in Conversation.messages{
            if let image = await loader.cachedImage(for: message){
                found[message.id] = image
            }
        }
        images = found
    }
}
