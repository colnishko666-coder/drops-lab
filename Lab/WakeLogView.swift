import SwiftUI
import UIKit

/// Shown when the wake listener misbehaves: the last steps it took, newest last.
///
/// The point is diagnosability. A crash inside the hand-off cannot be caught, so the
/// log line written just before it is the only evidence of where it died.
struct WakeLogView: View {
    @State private var text: String = WakeLog.read()

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .navigationTitle("Журнал")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    UIPasteboard.general.string = text
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                Button(role: .destructive) {
                    WakeLog.clear()
                    text = "Журнал очищен."
                } label: {
                    Image(systemName: "trash")
                }
            }
        }
        .onAppear { text = WakeLog.read() }
    }
}