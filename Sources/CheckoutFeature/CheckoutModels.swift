import Foundation
import Observation
import CoreModels
import Checkout

/// What the customer has chosen so far in one checkout. A new session for each checkout.
@MainActor
@Observable
public final class CheckoutSession {
    public var slot: DeliverySlot?
    public var delivery: any DeliveryOption = StandardDelivery()
    public var paymentMethod: PaymentChoice?
    public var discount: AppliedDiscount?

    public init() {}
}

/// A promo code that passed `DiscountPolicy`: the rule prices the order here, and the code as entered is sent with
/// the order so the server applies the same discount. One value, so the two can't get out of step.
public struct AppliedDiscount: Equatable, Sendable {
    public let code: String
    public let rule: DiscountCode

    public init(code: String, rule: DiscountCode) {
        self.code = code
        self.rule = rule
    }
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

/// The delivery section: standard or express, and the slot.
@MainActor
@Observable
public final class SlotPickerModel {
    public let deliveryOptions: [any DeliveryOption] = [StandardDelivery(), ExpressDelivery()]
    public private(set) var days: [(day: String, slots: [DeliverySlot])] = []
    public private(set) var errorMessage: String?
    private let session: CheckoutSession
    private let loader: DeliverySlotLoading
    private let policy: DeliverySlotPolicy
    private let itemsTotal: () -> Money
    private let postcode: String
    private let locale: Locale
    private let timeZone: TimeZone

    public init(session: CheckoutSession, loader: DeliverySlotLoading, policy: DeliverySlotPolicy,
                itemsTotal: @escaping () -> Money, postcode: String,
                locale: Locale = .current, timeZone: TimeZone = TimeZone(identifier: "Europe/Amsterdam")!) {
        self.session = session
        self.loader = loader
        self.policy = policy
        self.itemsTotal = itemsTotal
        self.postcode = postcode
        self.locale = locale
        self.timeZone = timeZone
    }

    public var selected: DeliverySlot? { session.slot }
    public var selectedDelivery: any DeliveryOption { session.delivery }

    public func select(_ delivery: any DeliveryOption) { session.delivery = delivery }

    /// Available, in the future, and not same-day after the cutoff.
    public func isBookable(_ slot: DeliverySlot) -> Bool { policy.isBookable(slot) }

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
        guard isBookable(slot) else { return }
        session.slot = slot
    }

    /// "08:00–10:00" in the store's time zone, whatever the device's.
    public func windowText(_ slot: DeliverySlot) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.locale = locale
        style.timeZone = timeZone
        return "\(slot.start.formatted(style))–\(slot.end.formatted(style))"
    }

    /// What this slot costs with the chosen option and the current cart.
    public func feeText(_ slot: DeliverySlot) -> String {
        session.delivery.fee(for: itemsTotal(), slotFee: slot.fee).formatted(locale: locale)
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
        let entered = code.uppercased().trimmingCharacters(in: .whitespaces)
        session.discount = nil
        guard let rule = codes[entered] else {
            message = String(localized: "That code isn't valid.", bundle: .module)
            return
        }
        do throws(DiscountError) {
            _ = try policy.apply(rule, to: itemsTotal())
            session.discount = AppliedDiscount(code: entered, rule: rule)
            message = String(localized: "Code applied.", bundle: .module)
        } catch {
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
    public var deliveryText: String { deliveryFee.formatted(locale: locale) }

    /// The same rule the server charges by: the option's fee for this slot and these items, before any discount.
    private var deliveryFee: Money {
        session.slot.map { session.delivery.fee(for: cart().total, slotFee: $0.fee) } ?? .zero
    }

    public var discountText: String? {
        guard let code = session.discount?.rule, let discounted = try? policy.apply(code, to: cart().total) else { return nil }
        return "−" + (cart().total - discounted).formatted(locale: locale)
    }

    public var totalText: String {
        var items = cart().total
        if let code = session.discount?.rule, let discounted = try? policy.apply(code, to: items) { items = discounted }
        return (items + deliveryFee).formatted(locale: locale)
    }

    public func placeOrderTapped() async {
        isPlacingOrder = true
        defer { isPlacingOrder = false }
        do {
            let request = try PlaceOrderRequest(cart: cart(), slot: session.slot?.id, delivery: session.delivery,
                                                discountCode: session.discount?.code)
            let order = try await placeOrder.execute(request)
            errorMessage = nil
            await onPlaced(order)
        } catch CheckoutError.outOfStock(let ids) {
            let names = cart().lines.filter { ids.contains($0.productID) }.map(\.name).formatted(.list(type: .and))
            errorMessage = String(localized: "Not enough in stock: \(names). Update your cart and try again.", bundle: .module)
        } catch CheckoutError.slotUnavailable {
            session.slot = nil
            errorMessage = String(localized: "That delivery slot is no longer available. Choose another one.", bundle: .module)
            await slot.onAppear()
        } catch CheckoutError.discountRejected {
            session.discount = nil
            errorMessage = String(localized: "That code can't be used on this order, so it was removed. Check the total and try again.", bundle: .module)
        } catch {
            errorMessage = String(localized: "Couldn't place your order. Nothing was charged; try again.", bundle: .module)
        }
    }
}
