// Licensed under GPL-3.0. See LICENSE.
//
//  AlborLocation.swift
//  Albor
//
//  Where this Mac is, for the weather's "Use my location" only. macOS is asked when that switch is
//  turned on, never at launch. One rough fix (about a kilometre) is taken each time the weather is
//  fetched; nothing keeps following you, and websites get none of it.
//

import CoreLocation
import Foundation

@MainActor @Observable
final class AlborLocation: NSObject, CLLocationManagerDelegate {
    static let shared = AlborLocation()

    enum Problem: Error { case refused, notAsked, unavailable }

    struct Place: Equatable {
        let name: String
        let latitude: Double
        let longitude: Double
    }

    /// macOS or the person said no; only System Settings can change that.
    private(set) var refused = false

    @ObservationIgnored private let manager = CLLocationManager()
    /// A new manager says "not determined" until macOS has answered it once.
    @ObservationIgnored private var answered = false
    @ObservationIgnored private var statusWaiters: [CheckedContinuation<Void, Never>] = []
    @ObservationIgnored private var fixWaiters: [CheckedContinuation<CLLocation, Error>] = []
    @ObservationIgnored private var lastPlace: Place?

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// The switch was turned on: asks macOS if it hasn't been asked. The answer refreshes the weather.
    func ask() {
        manager.requestWhenInUseAuthorization()
    }

    /// The place to fetch the weather for, rounded to about a kilometre before it leaves the Mac.
    func place() async throws -> Place {
        if !answered { await withCheckedContinuation { statusWaiters.append($0) } }
        switch manager.authorizationStatus {
        case .denied, .restricted: throw Problem.refused
        case .notDetermined: throw Problem.notAsked
        default: break
        }
        let fix = try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<CLLocation, Error>) in
            fixWaiters.append(waiter)
            if fixWaiters.count == 1 { manager.requestLocation() }
        }
        let latitude = (fix.coordinate.latitude * 100).rounded() / 100
        let longitude = (fix.coordinate.longitude * 100).rounded() / 100
        if let lastPlace, lastPlace.latitude == latitude, lastPlace.longitude == longitude { return lastPlace }
        let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: latitude, longitude: longitude)).first
        guard let name = mark?.locality ?? mark?.subAdministrativeArea ?? mark?.administrativeArea else {
            return Place(name: "Your location", latitude: latitude, longitude: longitude)   // not kept: the name is tried again
        }
        let place = Place(name: name, latitude: latitude, longitude: longitude)
        lastPlace = place
        return place
    }

    // MARK: CLLocationManagerDelegate (called on the main thread, where the manager was made)

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            let status = self.manager.authorizationStatus
            refused = status == .denied || status == .restricted
            answered = true
            statusWaiters.forEach { $0.resume() }
            statusWaiters = []
            if refused { finish(.failure(Problem.refused)) }
            // The person answered, now or later in System Settings.
            if status != .notDetermined, AlborWeather.shared.usesLocation {
                AlborWeather.shared.refresh(force: true)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last else { return }
        MainActor.assumeIsolated { finish(.success(fix)) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { finish(.failure(Problem.unavailable)) }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        let waiters = fixWaiters
        fixWaiters = []
        waiters.forEach { $0.resume(with: result) }
    }
}
