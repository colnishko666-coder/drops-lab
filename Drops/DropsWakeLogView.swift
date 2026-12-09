import SwiftUI
import UIKit

/// The wake listener's log, in the friendly app's style.
struct DropsWakeLogView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text: String = WakeLog.read()

    var body: some View {
        ZStack {
            Theme.pageGradient.ignoresSafeArea()
            ScrollView {
                Text(text)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.inkSoft)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.pagePadding)
            }
        }
        .navigationTitle("Журнал")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Готово") { dismiss() }
            }
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    UIPasteboard.general.string = text
                } label: {
                    Image(systemName: "doc.on.doc")
                }
            }
        }
        .onAppear { text = WakeLog.read() }
    }
}