import SwiftUI
import CoreModels

public struct CheckoutView: View {
    @Bindable private var model: CheckoutModel

    public init(model: CheckoutModel) {
        self.model = model
    }

    public var body: some View {
        Form {
            SlotPickerSection(model: model.slot)
            PaymentSection(model: model.payment)
            PromoCodeSection(model: model.promo)
            Section {
                row(String(localized: "Items", bundle: .module), model.itemsTotalText)
                row(String(localized: "Delivery", bundle: .module), model.deliveryText)
                if let discount = model.discountText { row(String(localized: "Discount", bundle: .module), discount) }
                row(String(localized: "Total", bundle: .module), model.totalText).font(.headline)
            }
            if let error = model.errorMessage {
                Section { Text(error).foregroundStyle(.red) }
            }
        }
        .navigationTitle(Text("Checkout", bundle: .module))
        .safeAreaInset(edge: .bottom) {
            Button { Task { await model.placeOrderTapped() } } label: {
                if model.isPlacingOrder {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Text("Place order", bundle: .module).frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!model.canPlaceOrder)
            .padding()
            .accessibilityIdentifier("checkout.placeOrder")
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).monospacedDigit()
        }
    }
}

struct SlotPickerSection: View {
    let model: SlotPickerModel

    var body: some View {
        Section(String(localized: "Delivery slot", bundle: .module)) {
            Picker(String(localized: "Delivery", bundle: .module), selection: Binding(
                get: { model.selectedDelivery.id },
                set: { id in model.deliveryOptions.first { $0.id == id }.map { model.select($0) } })) {
                ForEach(model.deliveryOptions, id: \.id) { option in
                    // Names come from the Checkout module; this catalog translates them.
                    Text(String(localized: String.LocalizationValue(option.name), bundle: .module)).tag(option.id)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("checkout.delivery")
            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            }
            ForEach(model.days, id: \.day) { day in
                VStack(alignment: .leading) {
                    Text(day.day).font(.subheadline.bold())
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(day.slots) { slot in
                                Button { model.select(slot) } label: {
                                    VStack {
                                        Text(model.windowText(slot)).font(.caption.monospacedDigit())
                                        Text(model.feeText(slot)).font(.caption2)
                                    }
                                    .padding(8)
                                    .background(model.selected == slot ? Color.accentColor.opacity(0.2) : Color.clear,
                                                in: RoundedRectangle(cornerRadius: 8))
                                }
                                .disabled(!model.isBookable(slot))
                                .accessibilityIdentifier("slot.\(slot.id.rawValue)")
                            }
                        }
                    }
                }
            }
        }
        .task { await model.onAppear() }
    }
}

struct PaymentSection: View {
    let model: PaymentPickerModel

    var body: some View {
        Section(String(localized: "Payment", bundle: .module)) {
            ForEach(PaymentChoice.allCases) { choice in
                Button { model.select(choice) } label: {
                    HStack {
                        Text(choice.title)
                        Spacer()
                        if model.selected == choice { Image(systemName: "checkmark") }
                    }
                }
                .accessibilityIdentifier("payment.\(choice.rawValue)")
            }
        }
    }
}

struct PromoCodeSection: View {
    @Bindable var model: PromoCodeModel

    var body: some View {
        Section(String(localized: "Promo code", bundle: .module)) {
            HStack {
                TextField(String(localized: "Code", bundle: .module), text: $model.code)
                    .autocorrectionDisabled()
                Button(String(localized: "Apply", bundle: .module)) { model.apply() }
            }
            if let message = model.message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
