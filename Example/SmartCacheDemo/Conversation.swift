import Foundation
import UIKit

struct ChatMessage: Identifiable, Sendable, Equatable{
    let id: Int
    let isMine: Bool
    let text: String
    let photoID: Int

    var isRemote: Bool{
        !isMine
    }
}

enum Conversation{
    static let photoWidth = 600
    static let photoHeight = 400

    static let messages: [ChatMessage] = {
        let lines: [(Bool, String)] = [
            (false, "Дивись, що знайшла на набережній"),
            (true, "Ось наш готель зранку"),
            (true, "Сніданок на терасі"),
            (false, "А ми вже на маяку"),
            (true, "Вид з вікна"),
            (true, "Знайшов ту кав'ярню"),
            (false, "Захід сонця вчора"),
            (true, "Карта маршруту"),
            (true, "Дорога вздовж моря"),
            (false, "Старе місто"),
            (true, "Вечеря"),
            (true, "Човни у порту"),
            (false, "Ринок уранці"),
            (true, "Сходи до пляжу"),
            (true, "Наш балкон"),
            (false, "Міст на світанку"),
            (true, "Квитки"),
            (true, "Кіт біля пекарні"),
            (false, "Площа ввечері"),
            (true, "Паркування"),
            (true, "Стежка в гори"),
            (false, "Туман над затокою"),
            (true, "Пляж після дощу"),
            (true, "Вивіска"),
            (false, "Феєрверк"),
            (true, "Валізи зібрані"),
            (true, "Останній кадр"),
            (false, "Фото з дрона"),
            (true, "Аеропорт"),
            (true, "Вдома")
        ]
        let remoteIDs = [237, 1025, 1003, 1016, 1024, 1011, 1015, 1035, 1039, 1043]
        var remoteCursor = 0

        return lines.enumerated().map{ index, line in
            let isMine = line.0
            let photoID: Int
            if isMine{
                photoID = index
            } else{
                photoID = remoteIDs[remoteCursor % remoteIDs.count]
                remoteCursor += 1
            }
            return ChatMessage(id: index, isMine: isMine, text: line.1, photoID: photoID)
        }
    }()

    static var remoteCount: Int{
        messages.filter{ $0.isRemote }.count
    }

    static func remoteURL(for message: ChatMessage) -> URL{
        URL(string: "https://picsum.photos/id/\(message.photoID)/\(photoWidth)/\(photoHeight)")!
    }

    static func drawPlaceholder(for message: ChatMessage) -> UIImage{
        let size = CGSize(width: photoWidth, height: photoHeight)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true

        return UIGraphicsImageRenderer(size: size, format: format).image{ context in
            let hue = Double(message.photoID % 12) / 12
            let base = UIColor(hue: hue, saturation: 0.45, brightness: 0.82, alpha: 1)
            base.setFill()
            context.fill(CGRect(origin: .zero, size: size))

            UIColor(white: 1, alpha: 0.22).setFill()
            for step in 0..<6{
                let inset = CGFloat(step) * 34
                context.cgContext.fillEllipse(in: CGRect(
                    x: inset, y: inset,
                    width: size.width - inset * 2, height: size.height - inset * 2
                ))
            }
        }
    }
}
