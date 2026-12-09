import SwiftUI
import UIKit

struct DumpView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("GATT дамп")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copied ? "Скопировано" : "Копировать") {
                        UIPasteboard.general.string = text
                        copied = true
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    ShareLink(item: text) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
    }
}

struct LogView: View {
    @EnvironmentObject var ble: BLEManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(ble.log) { line in
                HStack(alignment: .top, spacing: 8) {
                    Text(line.direction.rawValue)
                        .font(.system(.caption, design: .monospaced).bold())
                        .foregroundStyle(color(for: line.direction))
                    Text(line.text)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
            .navigationTitle("Лог")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Очистить", role: .destructive) { ble.clearLog() }
                }
            }
        }
    }

    private func color(for direction: BLEManager.LogLine.Direction) -> Color {
        switch direction {
        case .info: return .secondary
        case .tx: return .orange
        case .rx: return .green
        case .error: return .red
        }
    }
}
