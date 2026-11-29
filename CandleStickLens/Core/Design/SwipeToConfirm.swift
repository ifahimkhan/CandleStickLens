import SwiftUI

/// "Swipe to buy" — drag the thumb to the end to confirm an order.
///
/// Fires `action` once per completed swipe, ignores input while disabled, and gives VoiceOver users the same action
/// as a button. The travel distance comes from layout and is clamped finite and ≥ 0 before it reaches `.offset`.
/// Place it outside scroll views (e.g. in `.safeAreaInset(edge: .bottom)`) so the drag never fights scrolling.
struct SwipeToConfirm: View {
    let title: String
    let tint: Color
    var isEnabled = true
    let action: () -> Void

    @State private var dragOffset: CGFloat = 0
    @State private var isLocked = false
    @State private var completions = 0

    private let height: CGFloat = 52
    private let inset: CGFloat = 4

    var body: some View {
        GeometryReader { proxy in
            let thumb = height - 2 * inset
            let travel = Theme.clamped(proxy.size.width - thumb - 2 * inset)
            let offset = Theme.clamped(min(dragOffset, travel))
            let progress = travel > 0 ? offset / travel : 0

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(isEnabled ? tint : Color.secondary.opacity(0.35))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, thumb)
                    .opacity(1 - progress)
                RoundedRectangle(cornerRadius: Theme.cornerRadius - 1, style: .continuous)
                    .fill(Color.white)
                    .frame(width: thumb, height: thumb)
                    .overlay {
                        Image(systemName: "chevron.right.2")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(isEnabled ? tint : Color.secondary)
                    }
                    .offset(x: inset + offset)
                    .gesture(drag(travel: travel))
            }
        }
        .frame(height: height)
        .sensoryFeedback(.impact(weight: .medium), trigger: completions)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(isEnabled ? "Double-tap to confirm" : "Not available")
        .accessibilityAction {
            guard isEnabled, !isLocked else { return }
            confirm()
        }
    }

    private func drag(travel: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard isEnabled, !isLocked else { return }
                dragOffset = Theme.clamped(min(value.translation.width, travel))
            }
            .onEnded { _ in
                guard isEnabled, !isLocked else { return }
                if travel > 0, dragOffset >= travel * 0.85 {
                    dragOffset = travel
                    confirm()
                } else {
                    withAnimation(.spring(duration: 0.3)) { dragOffset = 0 }
                }
            }
    }

    /// Runs the action once, then slides the thumb home so a failed order can be retried.
    private func confirm() {
        isLocked = true
        completions += 1
        action()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            withAnimation(.spring(duration: 0.3)) { dragOffset = 0 }
            isLocked = false
        }
    }
}
