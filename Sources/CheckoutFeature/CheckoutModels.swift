import Foundation
import Observation
import CoreModels
import Checkout

/// What the customer has chosen so far in one checkout. A new session for each checkout.
@MainActor
@Observable
public final class CheckoutSession {
    public var slot: DeliverySlot?
    public var paymentMethod: PaymentChoice?
    public var discountCode: DiscountCode?

    public init() {}
}

public enum PaymentChoice: String, CaseIterable, Identifiable, Sendable {
    case payOnDelivery, giftCard
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .payOnDelivery: String(localized: "Pay on delivery", bundle: .module)
        case .giftCard: String(localized: "Gift card", bundle: .module)
        }
    }
}

/// The delivery slot section.
@MainActor
@Observable
public final class SlotPickerModel {
    public private(set) var days: [(day: String, slots: [DeliverySlot])] = []
    public private(set) var errorMessage: String?
    private let session: CheckoutSession
    private let loader: DeliverySlotLoading
    private let postcode: String
    private let locale: Locale
    private let timeZone: TimeZone

    public init(session: CheckoutSession, loader: DeliverySlotLoading, postcode: String,
                locale: Locale = .current, timeZone: TimeZone = TimeZone(identifier: "Europe/Amsterdam")!) {
        self.session = session
        self.loader = loader
        self.postcode = postcode
        self.locale = locale
        self.timeZone = timeZone
    }

    public var selected: DeliverySlot? { session.slot }

    public func onAppear() async {
        do {
            let slots = try await loader.slots(for: postcode)
            var dayStyle = Date.FormatStyle(date: .abbreviated, time: .omitted)
            dayStyle.locale = locale
            dayStyle.timeZone = timeZone
            let grouped = Dictionary(grouping: slots) { $0.start.formatted(dayStyle) }
            days = grouped.map { ($0.key, $0.value.sorted { $0.start < $1.start }) }.sorted { $0.slots[0].start < $1.slots[0].start }
            errorMessage = nil
        } catch {
            errorMessage = String(localized: "Couldn't load delivery slots.", bundle: .module)
        }
    }

    public func select(_ slot: DeliverySlot) {
        guard slot.isAvailable else { return }
        session.slot = slot
    }

    /// "08:00–10:00" in the store's time zone, whatever the device's.
    public func windowText(_ slot: DeliverySlot) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.locale = locale
        style.timeZone = timeZone
        return "\(slot.start.formatted(style))–\(slot.end.formatted(style))"
    }

    public func feeText(_ slot: DeliverySlot) -> String {
        slot.fee.formatted(locale: locale)
    }
}

/// The payment section. No real payments in this app.
@MainActor
@Observable
public final class PaymentPickerModel {
    private let session: CheckoutSession
    public init(session: CheckoutSession) { self.session = session }
    public var selected: PaymentChoice? { session.paymentMethod }
    public func select(_ choice: PaymentChoice) { session.paymentMethod = choice }
}

/// The promo code section.
@MainActor
@Observable
public final class PromoCodeModel {
    public var code = ""
    public private(set) var message: String?
    private let session: CheckoutSession
    private let policy: DiscountPolicy
    private let codes: [String: DiscountCode]
    private let itemsTotal: () -> Money

    public init(session: CheckoutSession, policy: DiscountPolicy, codes: [String: DiscountCode], itemsTotal: @escaping () -> Money) {
        self.session = session
        self.policy = policy
        self.codes = codes
        self.itemsTotal = itemsTotal
    }

    public func apply() {
        guard let discount = codes[code.uppercased().trimmingCharacters(in: .whitespaces)] else {
            session.discountCode = nil
            message = String(localized: "That code isn't valid.", bundle: .module)
            return
        }
        do throws(DiscountError) {
            _ = try policy.apply(discount, to: itemsTotal())
            session.discountCode = discount
            message = String(localized: "Code applied.", bundle: .module)
        } catch {
            session.discountCode = nil
            switch error {
            case .expired:
                message = String(localized: "That code has expired.", bundle: .module)
            case .belowMinimumSpend(let minimum):
                message = String(localized: "Spend at least \(minimum.formatted(locale: .current)) to use this code.", bundle: .module)
            }
        }
    }
}

/// Composes the sections and places the order.
@MainActor
@Observable
public final class CheckoutModel {
    public let slot: SlotPickerModel
    public let payment: PaymentPickerModel
    public let promo: PromoCodeModel
    public private(set) var isPlacingOrder = false
    public private(set) var errorMessage: String?

    private let session: CheckoutSession
    private let placeOrder: PlaceOrderUseCase
    private let policy: DiscountPolicy
    private let cart: () -> Cart
    private let locale: Locale
    private let onPlaced: @MainActor (Order) async -> Void

    public init(session: CheckoutSession, slot: SlotPickerModel, payment: PaymentPickerModel, promo: PromoCodeModel,
                placeOrder: PlaceOrderUseCase, policy: DiscountPolicy, cart: @escaping () -> Cart,
                locale: Locale = .current, onPlaced: @escaping @MainActor (Order) async -> Void) {
        self.session = session
        self.slot = slot
        self.payment = payment
        self.promo = promo
        self.placeOrder = placeOrder
        self.policy = policy
        self.cart = cart
        self.locale = locale
        self.onPlaced = onPlaced
    }

    public var canPlaceOrder: Bool {
        session.slot != nil && session.paymentMethod != nil && !cart().isEmpty && !isPlacingOrder
    }

    public var itemsTotalText: String { cart().total.formatted(locale: locale) }
    public var deliveryText: String { (session.slot?.fee ?? .zero).formatted(locale: locale) }

    public var discountText: String? {
        guard let code = session.discountCode, let discounted = try? policy.apply(code, to: cart().total) else { return nil }
        return "−" + (cart().total - discounted).formatted(locale: locale)
    }

    public var totalText: String {
        var items = cart().total
        if let code = session.discountCode, let discounted = try? policy.apply(code, to: items) { items = discounted }
        return (items + (session.slot?.fee ?? .zero)).formatted(locale: locale)
    }

    public func placeOrderTapped() async {
        isPlacingOrder = true
        defer { isPlacingOrder = false }
        do {
            let order = try await placeOrder.execute(cart(), slot: session.slot?.id)
            errorMessage = nil
            await onPlaced(order)
        } catch CheckoutError.outOfStock(let ids) {
            let names = cart().lines.filter { ids.contains($0.productID) }.map(\.name).formatted(.list(type: .and))
            errorMessage = String(localized: "Not enough in stock: \(names). Update your cart and try again.", bundle: .module)
        } catch {
            errorMessage = String(localized: "Couldn't place your order. Nothing was charged; try again.", bundle: .module)
        }
    }
}
