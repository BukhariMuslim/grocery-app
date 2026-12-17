import Foundation
import Testing
import CoreModels
@testable import Checkout

@Suite("Delivery slot policy")
struct DeliverySlotPolicyTests {
    private let amsterdam = DeliverySlotPolicy.storeCalendar()

    private func date(_ iso: String) -> Date {
        try! Date.ISO8601FormatStyle().parse(iso)
    }

    @Test("Same-day booking closes at 14:00 store time", arguments: [
        ("2026-12-10T13:59:00+01:00", true),
        ("2026-12-10T14:00:00+01:00", false),
    ])
    func cutoff(now: String, expected: Bool) {
        let sut = DeliverySlotPolicy(now: { date(now) }, calendar: amsterdam)
        #expect(sut.canBookSameDay() == expected)
    }

    @Test("The same instant is a different local hour in another time zone")
    func timeZoneMatters() {
        // 13:30 in London is 14:30 in Amsterdam: same-day booking is already closed for the store.
        let instant = date("2026-12-10T13:30:00Z")
        let store = DeliverySlotPolicy(now: { instant }, calendar: amsterdam)
        let london = DeliverySlotPolicy(now: { instant }, calendar: DeliverySlotPolicy.storeCalendar(timeZone: TimeZone(identifier: "Europe/London")!))
        #expect(!store.canBookSameDay())
        #expect(london.canBookSameDay())
    }

    @Test("A slot is bookable only if it's available, in the future, and not same-day after the cutoff")
    func bookable() {
        let now = date("2026-12-10T15:00:00+01:00")
        let sut = DeliverySlotPolicy(now: { now }, calendar: amsterdam)
        let laterToday = DeliverySlot(id: "today-18", start: date("2026-12-10T18:00:00+01:00"),
                                      end: date("2026-12-10T20:00:00+01:00"), fee: Money(4.99))
        let tomorrow = DeliverySlot(id: "tomorrow-08", start: date("2026-12-11T08:00:00+01:00"),
                                    end: date("2026-12-11T10:00:00+01:00"), fee: Money(3.99))
        let full = DeliverySlot(id: "tomorrow-10", start: date("2026-12-11T10:00:00+01:00"),
                                end: date("2026-12-11T12:00:00+01:00"), fee: Money(4.99), isAvailable: false)

        #expect(!sut.isBookable(laterToday))
        #expect(sut.isBookable(tomorrow))
        #expect(!sut.isBookable(full))
    }
}
