import SwiftUI
import SwiftData
import UIKit

extension Notification.Name {
    static let deviceDidShake = Notification.Name("GloveboxDeviceDidShake")
}

/// Shake to undo, as in other iPhone apps.
extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { NotificationCenter.default.post(name: .deviceDidShake, object: nil) }
        super.motionEnded(motion, with: event)
    }
}

/// The strip above the tab bar after an edit: "Split drive · Undo". Also handles shake to undo.
struct UndoBanner: View {
    @Environment(\.modelContext) private var ctx
    @State private var history = EditHistory.shared
    @State private var askShake = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            Spacer()
            if let b = history.banner {
                HStack(spacing: 12) {
                    Image(systemName: b.offersUndo ? "checkmark.circle.fill" : "arrow.uturn.backward.circle.fill")
                        .foregroundStyle(Color.businessBright)
                    Text(b.text).font(GBType.text(.subheadline, .semibold)).lineLimit(1)
                    Spacer()
                    if b.offersUndo {
                        Button("Undo") { history.undo(ctx) }
                            .font(GBType.text(.subheadline, .bold))
                            .foregroundStyle(Color.personal)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.paper.opacity(0.12)))
                .padding(.horizontal, 12)
                .padding(.bottom, 64)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .combine)
                .accessibilityAction(named: "Undo") { if b.offersUndo { history.undo(ctx) } }
            }
        }
        .allowsHitTesting(history.banner != nil)
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in
            if history.canUndo { askShake = true }
        }
        .alert("Undo \(history.undoLabel?.lowercased() ?? "the last edit")?", isPresented: $askShake) {
            Button("Undo") { history.undo(ctx) }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// Toolbar button that undoes the last edit; hidden when there is nothing to undo.
struct UndoToolbarButton: View {
    @Environment(\.modelContext) private var ctx
    @State private var history = EditHistory.shared

    var body: some View {
        if history.canUndo {
            Button { history.undo(ctx) } label: { Image(systemName: "arrow.uturn.backward") }
                .accessibilityLabel("Undo \(history.undoLabel ?? "")")
        }
    }
}
