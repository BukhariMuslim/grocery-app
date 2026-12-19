import SwiftUI

/// A price, with the old price struck through when there's an offer. Takes formatted strings,
/// so it knows nothing about products or currencies.
public struct PriceLabel: View {
    private let price: String
    private let wasPrice: String?

    public init(price: String, wasPrice: String? = nil) {
        self.price = price
        self.wasPrice = wasPrice
    }

    public var body: some View {
        HStack(spacing: 6) {
            Text(price).font(.headline.monospacedDigit())
            if let wasPrice {
                Text(wasPrice)
                    .font(.subheadline.monospacedDigit())
                    .strikethrough()
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("was \(wasPrice)", bundle: .module))
            }
        }
    }
}

/// A small capsule label. The caller decides the text and the meaning.
public struct BadgeView: View {
    public enum Style: Sendable { case warning, offer, neutral }

    private let text: String
    private let style: Style

    public init(_ text: String, style: Style) {
        self.text = text
        self.style = style
    }

    public var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private var color: Color {
        switch style {
        case .warning: .red
        case .offer: .green
        case .neutral: .secondary
        }
    }
}

/// A count on top of an icon, such as items in the cart.
public struct CountBadge: View {
    private let count: Int

    public init(count: Int) {
        self.count = count
    }

    public var body: some View {
        if count > 0 {
            Text(count, format: .number)
                .font(.caption2.weight(.bold).monospacedDigit())
                .padding(.horizontal, 5)
                .frame(minWidth: 18, minHeight: 18)
                .background(.red, in: Capsule())
                .foregroundStyle(.white)
        }
    }
}

/// The four states every loading screen has. Generic over the loaded value.
public enum LoadState<Value> {
    case loading
    case loaded(Value)
    case empty
    case failed(message: String)
}

extension LoadState: Equatable where Value: Equatable {}
extension LoadState: Sendable where Value: Sendable {}

public struct LoadStateView<Value, Content: View>: View {
    private let state: LoadState<Value>
    private let emptyTitle: LocalizedStringResource
    private let retry: () -> Void
    private let content: (Value) -> Content

    public init(state: LoadState<Value>, emptyTitle: LocalizedStringResource, retry: @escaping () -> Void,
                @ViewBuilder content: @escaping (Value) -> Content) {
        self.state = state
        self.emptyTitle = emptyTitle
        self.retry = retry
        self.content = content
    }

    public var body: some View {
        switch state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let value):
            content(value)
        case .empty:
            ContentUnavailableView(String(localized: emptyTitle), systemImage: "basket")
        case .failed(let message):
            ContentUnavailableView {
                Label(message, systemImage: "wifi.exclamationmark")
            } actions: {
                Button(String(localized: "Try again", bundle: .module), action: retry)
                    .accessibilityIdentifier("loadState.retry")
            }
        }
    }
}
