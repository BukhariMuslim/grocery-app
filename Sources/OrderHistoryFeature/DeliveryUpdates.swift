import SwiftUI
import Observation
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

/// The notification permission, behind a protocol: `UNNotificationSettings` can't be created in tests,
/// but `UNAuthorizationStatus` is a plain enum.
public protocol NotificationPermission: Sendable {
    func status() async -> UNAuthorizationStatus
    func request() async throws -> Bool
}

/// The real permission. Thin: it only translates, so there's nothing in it to test.
public struct SystemNotificationPermission: NotificationPermission {
    public init() {}

    public func status() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    public func request() async throws -> Bool {
        try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }
}

/// Whether to offer delivery updates, and how.
@MainActor
@Observable
public final class DeliveryUpdatesModel {
    public enum Prompt: Equatable, Sendable {
        case none          // already allowed (or provisional): nothing to show
        case askPermission // never asked: offer to turn them on
        case openSettings  // denied: only Settings can change it
    }

    public private(set) var prompt: Prompt = .none
    private let permission: NotificationPermission

    public init(permission: NotificationPermission) {
        self.permission = permission
    }

    public func onAppear() async {
        prompt = Self.prompt(for: await permission.status())
    }

    public func turnOnTapped() async {
        _ = try? await permission.request()
        await onAppear()
    }

    static func prompt(for status: UNAuthorizationStatus) -> Prompt {
        switch status {
        case .notDetermined: .askPermission
        case .denied: .openSettings
        default: .none
        }
    }
}

struct DeliveryUpdatesBanner: View {
    let model: DeliveryUpdatesModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch model.prompt {
        case .none:
            EmptyView()
        case .askPermission:
            HStack {
                Text("Get delivery updates", bundle: .module).font(.subheadline)
                Spacer()
                Button(String(localized: "Turn on", bundle: .module)) { Task { await model.turnOnTapped() } }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("deliveryUpdates.turnOn")
            }
        case .openSettings:
            VStack(alignment: .leading, spacing: 6) {
                Text("Turn on notifications in Settings to get delivery updates.", bundle: .module).font(.subheadline)
                #if os(iOS)
                Button(String(localized: "Open Settings", bundle: .module)) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                #endif
            }
        }
    }
}
