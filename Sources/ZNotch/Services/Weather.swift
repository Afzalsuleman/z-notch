import CoreLocation
import Foundation
import MapKit
import ZNotchCore

struct Forecast: Codable, Equatable {
    struct Now: Codable, Equatable { var temperature_2m, apparent_temperature, wind_speed_10m, relative_humidity_2m: Double; var weather_code, is_day: Int }
    struct Hourly: Codable, Equatable { var time: [Double], temperature_2m: [Double?], weather_code: [Int?] }
    struct Daily: Codable, Equatable { var time: [Double], weather_code: [Int?], temperature_2m_max, temperature_2m_min: [Double?], sunrise, sunset: [Double]; var precipitation_probability_max: [Double?]? = nil, uv_index_max: [Double?]? = nil }
    var current: Now, hourly: Hourly, daily: Daily, timezone: String
}

/// The forecast comes from Open-Meteo: free, no key, no account, and it only gets the city's rounded coordinates. City names come from Apple Maps.
@MainActor final class Weather: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    struct City: Identifiable { var id: String, name: String, detail: String, place: Place?, found: MKLocalSearchCompletion? }
    @Published var forecast: Forecast?
    @Published var cities: [City] = []
    @Published var error: String?
    @Published var loading = false
    @Published var locating = false
    /// Off in tests and snapshots, so they never raise the location question.
    var mayAsk = false
    private var typed = "", asked = false, located = Date.distantPast
    private lazy var names: MKLocalSearchCompleter = {
        let c = MKLocalSearchCompleter(); c.delegate = self; c.resultTypes = .address; c.region = MKCoordinateRegion(.world)
        if #available(macOS 15, *) { c.addressFilter = MKAddressFilter(including: [.locality]) }
        return c
    }()
    private lazy var locator = Locator()
    private var fetched: (Place, Date)?
    private let settings: Settings
    init(_ s: Settings) { settings = s; super.init() }

    func refresh(force: Bool = false) async {
        guard !Demo.on else { return }
        if settings.p.place?.auto == true, mayAsk, Date().timeIntervalSince(located) > 1800 { locate(quiet: true) }
        guard let place = settings.p.place, !loading else { return }
        if !force, let f = fetched, f.0 == place, Date().timeIntervalSince(f.1) < 1200 { return }
        loading = true; defer { loading = false }
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(format: "%.2f", place.latitude)), .init(name: "longitude", value: String(format: "%.2f", place.longitude)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,relative_humidity_2m,is_day"),
            .init(name: "hourly", value: "temperature_2m,weather_code"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max,uv_index_max"),
            .init(name: "forecast_days", value: "10"), .init(name: "timezone", value: "auto"), .init(name: "timeformat", value: "unixtime"),
        ]
        do {
            forecast = try JSONDecoder().decode(Forecast.self, from: try await Net.get(c.url!)); fetched = (place, Date()); error = nil
        } catch is CancellationError {} catch let e as URLError where e.code == .cancelled {} // the screen was left
        catch { self.error = "Weather didn't load: \(error.localizedDescription)" }
    }
    /// Suggestions while you type.
    func suggest(_ text: String) {
        typed = text.trimmingCharacters(in: .whitespaces); error = nil
        if typed.isEmpty { names.cancel(); cities = [] } else { names.queryFragment = typed }
    }
    nonisolated func completerDidUpdateResults(_ c: MKLocalSearchCompleter) {
        MainActor.assumeIsolated {
            guard !typed.isEmpty else { return }
            let list = c.results.prefix(6).map { City(id: "\($0.title)|\($0.subtitle)", name: $0.title, detail: $0.subtitle, place: nil, found: $0) }
            if !list.isEmpty || !c.isSearching { cities = list }
        }
    }
    nonisolated func completer(_ c: MKLocalSearchCompleter, didFailWithError e: Error) { MainActor.assumeIsolated { let t = typed; Task { await search(t) } } }
    /// The slower way, by whole names, for when Apple Maps has no answer.
    func search(_ name: String) async {
        struct Reply: Decodable { struct Hit: Decodable { var id: Int, name: String, latitude, longitude: Double, country: String?, admin1: String? }; var results: [Hit]? }
        guard !name.isEmpty else { return }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "6")]
        do {
            let hits = try JSONDecoder().decode(Reply.self, from: try await Net.get(c.url!)).results ?? []
            guard typed == name else { return }
            cities = hits.map { City(id: "\($0.id)", name: $0.name, detail: [$0.admin1, $0.country].compactMap { $0 }.joined(separator: ", "), place: Place(name: $0.name, latitude: $0.latitude, longitude: $0.longitude), found: nil) }
            error = cities.isEmpty ? "No city called “\(name)”." : nil
        } catch { self.error = "Search didn't work: \(error.localizedDescription)" }
    }
    /// True when the city is set.
    func pick(_ c: City) async -> Bool {
        var place = c.place
        if place == nil, let f = c.found, let at = try? await MKLocalSearch(request: .init(completion: f)).start().mapItems.first?.placemark.coordinate {
            place = Place(name: String(c.name.prefix { $0 != "," }), latitude: at.latitude, longitude: at.longitude)
        }
        guard let place else { error = "“\(c.name)” couldn't be looked up. Check your internet connection."; return false }
        use(place); return true
    }
    private func use(_ p: Place) { settings.p.place = p; typed = ""; cities = []; error = nil; forecast = nil; loading = false; Task { await refresh(force: true) } }

    var locationOff: Bool { mayAsk && locator.denied }
    /// Asks once by itself, when Weather is opened without a city.
    func locateFirst() { if mayAsk, !asked, settings.p.place == nil, !locator.denied { asked = true; locate() } }
    func locate(quiet: Bool = false) {
        guard mayAsk, !locating else { return }
        located = Date(); if !quiet { locating = true; error = nil }
        locator.find { [weak self] at in
            guard let self else { return }
            guard let at else { if !quiet { self.locating = false; self.error = self.locator.denied ? "Location is off for Z Notch. Pick a city, or allow it in System Settings." : "Your location wasn't found. Pick a city instead." }; return }
            Task {
                let name = try? await CLGeocoder().reverseGeocodeLocation(at).first.flatMap { $0.locality ?? $0.administrativeArea ?? $0.name }
                self.locating = false
                // A city picked in the meantime wins over a quiet update.
                if quiet { guard let old = self.settings.p.place, old.auto == true, CLLocation(latitude: old.latitude, longitude: old.longitude).distance(from: at) > 5000 else { return } }
                self.use(Place(name: name ?? "Here", latitude: at.coordinate.latitude, longitude: at.coordinate.longitude, auto: true))
            }
        }
    }
    func degrees(_ c: Double?) -> String { c.map { "\(Int((settings.p.fahrenheit ? $0 * 9 / 5 + 32 : $0).rounded()))°" } ?? "–" }

    nonisolated static func describe(_ code: Int, day: Bool = true) -> (String, String) {
        switch code {
        case 0: ("Clear", day ? "sun.max.fill" : "moon.stars.fill"); case 1, 2: ("Partly cloudy", day ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3: ("Overcast", "cloud.fill"); case 45, 48: ("Fog", "cloud.fog.fill"); case 51...57: ("Drizzle", "cloud.drizzle.fill")
        case 61...67: ("Rain", "cloud.rain.fill"); case 71...77, 85, 86: ("Snow", "cloud.snow.fill"); case 80...82: ("Showers", "cloud.heavyrain.fill")
        case 95...99: ("Thunderstorm", "cloud.bolt.rain.fill"); default: ("Unknown", "questionmark")
        }
    }
}

/// Asks macOS where this Mac is, to about a kilometre or so.
@MainActor final class Locator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var answer: ((CLLocation?) -> Void)?
    override init() { super.init(); manager.delegate = self; manager.desiredAccuracy = kCLLocationAccuracyKilometer }
    var denied: Bool { [.denied, .restricted].contains(manager.authorizationStatus) }
    func find(_ done: @escaping (CLLocation?) -> Void) { answer = done; go() }
    private func go() {
        guard answer != nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: finish(nil)
        default: manager.requestLocation()
        }
    }
    private func finish(_ l: CLLocation?) { let a = answer; answer = nil; a?(l) }
    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) { MainActor.assumeIsolated { if manager.authorizationStatus != .notDetermined { go() } } }
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) { let last = l.last; MainActor.assumeIsolated { finish(last) } }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError e: Error) { MainActor.assumeIsolated { finish(nil) } }
}

enum Net {
    static func get(_ url: URL) async throws -> Data {
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.setValue("ZNotch/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: r)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
