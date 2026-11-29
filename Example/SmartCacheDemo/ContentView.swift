import SwiftUI

struct ContentView: View{
    @State private var model = DemoViewModel()

    var body: some View{
        ScrollView{
            VStack(alignment: .leading, spacing: 18){
                header
                controls
                if model.hasRun || model.isRunning{
                    ReportView(report: model.report, showsTiers: model.mode != .nsCache)
                }
                legend
                thread
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
    }

    private var header: some View{
        VStack(alignment: .leading, spacing: 6){
            Text("Світлини з подорожі")
                .font(.largeTitle.bold())
            Text("""
                Листування на 30 фото. Свої лежать на пристрої й читаються за мілісекунди, \
                отримані треба щоразу тягнути з мережі. Бюджет пам'яті 8 МБ — це приблизно 8 фото з 30. \
                «Прогін» тричі проходить історію вгору і вниз, як робить людина, що гортає переписку.
                """)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var controls: some View{
        VStack(alignment: .leading, spacing: 10){
            Picker("Кеш", selection: Binding(get: { model.mode }, set: { model.select($0) })){
                ForEach(DemoViewModel.Mode.allCases){ mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .disabled(model.isRunning)

            Text(model.mode.explanation)
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(spacing: 14){
                Button{
                    Task{ await model.run() }
                } label: {
                    Text(model.isRunning ? "Гортаємо…" : "Прогін")
                        .font(.headline)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(model.isRunning)

                if model.isRunning{
                    ProgressView(value: model.progress)
                        .frame(maxWidth: 160)
                }
            }

            if model.report.offlineFallbacks > 0{
                Label("Мережа недоступна, \(model.report.offlineFallbacks) фото замінено заглушкою",
                      systemImage: "wifi.slash")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var legend: some View{
        Text(model.hasRun
             ? "Що лишилось у кеші: видиме фото — у кеші, сіра рамка — доведеться завантажувати знову."
             : "Натисніть «Прогін», щоб побачити, що кеш вирішив залишити.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private var thread: some View{
        LazyVStack(spacing: 14){
            ForEach(Conversation.messages){ message in
                MessageBubble(message: message, image: model.images[message.id])
            }
        }
    }
}

struct MessageBubble: View{
    let message: ChatMessage
    let image: UIImage?

    var body: some View{
        HStack{
            if message.isMine{
                Spacer(minLength: 60)
            }
            VStack(alignment: .leading, spacing: 6){
                photo
                HStack(spacing: 6){
                    Image(systemName: message.isRemote ? "icloud.and.arrow.down" : "iphone")
                        .font(.caption2)
                    Text(message.text)
                        .font(.caption)
                }
                .foregroundStyle(message.isMine ? Color.white.opacity(0.9) : Color.secondary)
            }
            .padding(10)
            .background(message.isMine ? Color.accentColor : Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            if !message.isMine{
                Spacer(minLength: 60)
            }
        }
    }

    private var photo: some View{
        ZStack{
            if let image{
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(3.0 / 2.0, contentMode: .fill)
            } else{
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(.tertiary)
                    .background(Color(.tertiarySystemFill).clipShape(RoundedRectangle(cornerRadius: 12)))
                    .aspectRatio(3.0 / 2.0, contentMode: .fit)
                    .overlay{
                        Image(systemName: "arrow.down.circle")
                            .font(.title2)
                            .foregroundStyle(.tertiary)
                    }
            }
        }
        .frame(width: 210, height: 140)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
