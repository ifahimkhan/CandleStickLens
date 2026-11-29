import SwiftUI

/// Text tabs with an accent underline under the selected one — Holdings / Closed, Executed / Baskets,
/// Watchlist 1…5. Takes only its own height (a horizontal `ScrollView` would otherwise grab a share of a `VStack`),
/// and the underline takes the label's width, so no size is computed from layout.
struct TabStrip<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: Theme.Spacing.xl) {
                ForEach(items, id: \.self) { item in
                    tab(item)
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func tab(_ item: Item) -> some View {
        let isSelected = item == selection
        return Button {
            selection = item
        } label: {
            VStack(spacing: Theme.Spacing.s) {
                Text(title(item))
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Theme.accent : .secondary)
                Rectangle()
                    .fill(isSelected ? Theme.accent : Color.clear)
                    .frame(height: 2)
            }
            .fixedSize()
            .padding(.top, Theme.Spacing.m)
            .frame(minHeight: Theme.minTouch, alignment: .bottom)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
