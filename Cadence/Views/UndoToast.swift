import SwiftUI

/// Holds the one action that can currently be taken back. Lives at the root so a tick on any
/// screen surfaces the same toast, and so switching tabs does not lose the chance to undo.
@Observable
final class UndoCenter {
    struct Pending: Identifiable {
        let id = UUID()
        let label: String
        let revert: () -> Void
    }

    private(set) var pending: Pending?
    private var expiry: Task<Void, Never>?

    /// Offers an undo for a few seconds. A second action replaces the first instead of
    /// queueing behind it — an undo stack you cannot see is worse than none.
    func offer(_ label: String, revert: @escaping () -> Void) {
        expiry?.cancel()
        let item = Pending(label: label, revert: revert)
        withAnimation(.snappy(duration: 0.25)) { pending = item }

        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard self?.pending?.id == item.id else { return }
                withAnimation(.snappy(duration: 0.25)) { self?.pending = nil }
            }
        }
    }

    func undo() {
        guard let pending else { return }
        expiry?.cancel()
        pending.revert()
        withAnimation(.snappy(duration: 0.25)) { self.pending = nil }
    }

    func dismiss() {
        expiry?.cancel()
        withAnimation(.snappy(duration: 0.25)) { pending = nil }
    }
}

struct UndoToast: View {
    let pending: UndoCenter.Pending
    var onUndo: () -> Void

    var body: some View {
        Button(action: onUndo) {
            HStack(spacing: 14) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.accent)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Undo")
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                    Text(pending.label)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(.quaternary, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
