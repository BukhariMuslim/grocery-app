import Foundation
import CoreModels

/// Which delivery slots can still be booked. Same-day slots close at 14:00 store time.
/// The clock and calendar are injected, so tests fix both the time and the time zone.
public struct DeliverySlotPolicy: Sendable {
    public static let sameDayCutoffHour = 14

    private let now: @Sendable () -> Date
    private let calendar: Calendar

    public init(now: @escaping @Sendable () -> Date, calendar: Calendar) {
        self.now = now
        self.calendar = calendar
    }

    public func canBookSameDay() -> Bool {
        calendar.component(.hour, from: now()) < Self.sameDayCutoffHour
    }

    public func isBookable(_ slot: DeliverySlot) -> Bool {
        guard slot.isAvailable, slot.start > now() else { return false }
        return !calendar.isDate(slot.start, inSameDayAs: now()) || canBookSameDay()
    }

    /// The store's calendar: Gregorian, in the store's time zone, whatever the device uses.
    public static func storeCalendar(timeZone: TimeZone = TimeZone(identifier: "Europe/Amsterdam")!) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
