import CoreLocation

/// 问一次大概的位置。只在 App 打开时用，不在后台跟踪。
@MainActor
final class LocationFinder: NSObject, @preconcurrency CLLocationManagerDelegate {
    enum Answer: Equatable {
        case place(Place)
        /// 用户没有允许定位。
        case notAllowed
        /// 允许了，但这次没定到。
        case notFound
    }

    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<Answer, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        // 几公里的误差就够了，最省电，也最保护隐私。
        manager.desiredAccuracy = kCLLocationAccuracyReduced
    }

    /// 还没问过时，系统会弹出询问。
    func find() async -> Answer {
        await withCheckedContinuation { continuation in
            waiting.append(continuation)
            if waiting.count == 1 { proceed() }
        }
    }

    private func proceed() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        default: finish(.notAllowed)
        }
    }

    private func finish(_ answer: Answer) {
        let all = waiting
        waiting = []
        all.forEach { $0.resume(returning: answer) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // 刚建好时系统也会通知一次，那时用户还没回答。
        guard !waiting.isEmpty, manager.authorizationStatus != .notDetermined else { return }
        proceed()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let place = locations.last.flatMap { Place(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) }
        finish(place.map(Answer.place) ?? .notFound)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        finish(.notFound)
    }
}
