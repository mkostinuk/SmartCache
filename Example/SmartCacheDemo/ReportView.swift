import SwiftUI

struct ReportView: View{
    let report: LoaderReport
    let showsTiers: Bool

    var body: some View{
        Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 12){
            GridRow{
                metric("Очікування", report.waitedText, highlighted: true)
                metric("Завантажень з мережі", "\(report.remoteLoads) / \(Conversation.remoteCount * DemoViewModel.passes)")
            }
            GridRow{
                metric("Завантажень усього", "\(report.loads)")
                metric("Влучань", "\(report.hits)")
            }
            if showsTiers{
                GridRow{
                    metric("У пам'яті", report.memoryText)
                    metric("Декодованих / стиснутих", "\(report.decodedEntries) / \(report.compressedEntries)")
                }
            }
        }
    }

    private func metric(_ title: String, _ value: String, highlighted: Bool = false) -> some View{
        VStack(alignment: .leading, spacing: 2){
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(highlighted ? .title2.bold() : .title3)
                .foregroundStyle(highlighted ? Color.accentColor : .primary)
                .contentTransition(.numericText())
        }
    }
}
