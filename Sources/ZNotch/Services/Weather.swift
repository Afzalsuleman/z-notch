import Foundation
import ZNotchCore

struct Forecast: Codable, Equatable {
    struct Now: Codable, Equatable { var temperature_2m, apparent_temperature, wind_speed_10m, relative_humidity_2m: Double; var weather_code, is_day: Int }
    struct Hourly: Codable, Equatable { var time: [Double], temperature_2m: [Double?], weather_code: [Int?] }
    struct Daily: Codable, Equatable { var time: [Double], weather_code: [Int?], temperature_2m_max, temperature_2m_min: [Double?], sunrise, sunset: [Double]; var precipitation_probability_max: [Double?]? = nil, uv_index_max: [Double?]? = nil }
    var current: Now, hourly: Hourly, daily: Daily, timezone: String
}

/// Open-Meteo: free, no key, no account. Only the chosen city's coordinates are sent.
@MainActor final class Weather: ObservableObject {
    struct City: Decodable, Identifiable { var id: Int, name: String, latitude, longitude: Double, country: String?, admin1: String? }
    @Published var forecast: Forecast?
    @Published var cities: [City] = []
    @Published var error: String?
    @Published var loading = false
    private var fetched: (Place, Date)?
    private let settings: Settings
    init(_ s: Settings) { settings = s }

    func refresh(force: Bool = false) async {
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
        } catch { self.error = "Weather didn't load: \(error.localizedDescription)" }
    }
    func search(_ name: String) async {
        struct Reply: Decodable { var results: [City]? }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "6")]
        do {
            cities = try JSONDecoder().decode(Reply.self, from: try await Net.get(c.url!)).results ?? []
            error = cities.isEmpty ? "No city called “\(name)”." : nil
        } catch { self.error = "Search didn't work: \(error.localizedDescription)" }
    }
    func pick(_ c: City) { settings.p.place = Place(name: c.name, latitude: c.latitude, longitude: c.longitude); cities = []; forecast = nil; Task { await refresh(force: true) } }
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

enum Net {
    static func get(_ url: URL) async throws -> Data {
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.setValue("ZNotch/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: r)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
