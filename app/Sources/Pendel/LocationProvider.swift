import Foundation
import CoreLocation

/// Thin CoreLocation wrapper. Delivers a coarse, low-power location fix and the
/// authorization status to the store via callbacks. Town-level proximity is all
/// we need (e.g. Nootdorp vs Rotterdam), so accuracy is kept modest and updates
/// only fire after meaningful movement to spare battery.
@MainActor
final class LocationProvider: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    /// Called with each new location fix.
    var onUpdate: ((CLLocation) -> Void)?
    /// Called whenever the authorization status changes (and once at start).
    var onAuth: ((CLAuthorizationStatus) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 250   // only update after ~250 m of movement
    }

    /// Begin delivering updates if already authorized; always reports current status.
    func start() {
        let status = manager.authorizationStatus
        onAuth?(status)
        if Self.isAuthorized(status) { beginUpdates() }
    }

    /// Prompt for permission (no-op once decided).
    func requestAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    private func beginUpdates() {
        manager.startUpdatingLocation()
        manager.requestLocation()
    }

    static func isAuthorized(_ status: CLAuthorizationStatus) -> Bool {
        switch status {
        case .authorizedAlways, .authorizedWhenInUse: return true
        default: return false
        }
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.onAuth?(status)
            if Self.isAuthorized(status) { self.beginUpdates() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in self.onUpdate?(loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Transient failure — keep the last known fix; nothing to do.
    }
}
