import SwiftUI

enum FastTooltipConfiguration {
    static let defaultDelayMilliseconds = 400
    static let defaultDelay: Duration = .milliseconds(defaultDelayMilliseconds)
    static let maximumWidth: CGFloat = 280
}

func normalizedFastTooltipText(_ text: String?) -> String? {
    let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? nil : trimmed
}

private struct FastTooltipModifier: ViewModifier {
    let text: String
    let edge: Edge
    let delay: Duration

    @State private var displayTask: Task<Void, Never>?
    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .onHover(perform: updateHover)
            .popover(
                isPresented: $isPresented,
                attachmentAnchor: .rect(.bounds),
                arrowEdge: edge
            ) {
                FastTooltipBubble(text: text)
            }
            .onDisappear(perform: cancelPresentation)
    }

    private func updateHover(_ isHovering: Bool) {
        displayTask?.cancel()
        displayTask = nil

        guard isHovering else {
            isPresented = false
            return
        }

        displayTask = Task { @MainActor in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            isPresented = true
        }
    }

    private func cancelPresentation() {
        displayTask?.cancel()
        displayTask = nil
        isPresented = false
    }
}

/// Sizes the text from its content alone. The popover window can probe its content
/// with a zero width, and text that wraps to that width reports a height of one
/// line per character, leaving a tall, mostly empty popover.
private struct FastTooltipTextLayout: Layout {
    let maximumWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        textSize(subviews)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(textSize(subviews)))
    }

    private func textSize(_ subviews: Subviews) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let idealSize = text.sizeThatFits(.unspecified)
        guard idealSize.width > maximumWidth else { return idealSize }
        return text.sizeThatFits(ProposedViewSize(width: maximumWidth, height: nil))
    }
}

struct FastTooltipBubble: View {
    let text: String

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var accessibilityContrast

    var body: some View {
        FastTooltipTextLayout(maximumWidth: FastTooltipConfiguration.maximumWidth) {
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.regularMaterial)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(accessibilityContrast == .increased ? 0.42 : 0.18),
                    lineWidth: accessibilityContrast == .increased ? 1 : 0.5
                )
        }
        .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
    }
}

extension View {
    @ViewBuilder
    func fastTooltip(
        _ text: String?,
        edge: Edge = .top,
        delay: Duration = FastTooltipConfiguration.defaultDelay
    ) -> some View {
        if let text = normalizedFastTooltipText(text) {
            modifier(FastTooltipModifier(text: text, edge: edge, delay: delay))
        } else {
            self
        }
    }
}
