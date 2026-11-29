import SwiftUI

/// Rounded search box — "Search & add". A clear button appears while there is text; `trailing` shows a short note
/// such as "3 / 50". The caller owns the focus state so it can switch into search results.
struct SearchField: View {
    let prompt: String
    @Binding var text: String
    var trailing: String? = nil
    var focus: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused(focus)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: Theme.minTouch, minHeight: Theme.minTouch)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            } else if let trailing {
                Text(trailing)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, Theme.Spacing.m)
        .padding(.trailing, text.isEmpty ? Theme.Spacing.m : 0)
        .frame(minHeight: Theme.minTouch)
        .background(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .fill(Theme.fill)
        )
    }
}
