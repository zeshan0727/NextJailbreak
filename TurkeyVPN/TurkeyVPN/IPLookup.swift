import Foundation

/// Checks which public IP and country the phone is using right now.
final class IPLookup: ObservableObject {
    struct Result: Equatable {
        let ip: String
        let countryCode: String
        let countryName: String?
        let city: String?

        var isTurkey: Bool { countryCode.uppercased() == "TR" }

        var flag: String {
            let base: UInt32 = 127397
            return countryCode.uppercased().unicodeScalars
                .compactMap { UnicodeScalar(base + $0.value) }
                .map { String($0) }
                .joined()
        }

        var summary: String {
            let place = [city, countryName ?? countryCode].compactMap { $0 }.filter { !$0.isEmpty }
            return "\(flag) \(place.joined(separator: ", ")) · \(ip)"
        }
    }

    @Published private(set) var result: Result?
    @Published private(set) var isChecking = false
    @Published private(set) var errorMessage: String?

    private struct IPWhoResponse: Decodable {
        let success: Bool?
        let ip: String?
        let country: String?
        let country_code: String?
        let city: String?
    }

    private struct CountryIsResponse: Decodable {
        let ip: String?
        let country: String?
    }

    func check() {
        guard !isChecking else { return }
        isChecking = true
        errorMessage = nil
        let session = URLSession(configuration: .ephemeral)

        request(session, "https://ipwho.is/") { [weak self] data in
            if let data,
               let decoded = try? JSONDecoder().decode(IPWhoResponse.self, from: data),
               decoded.success != false,
               let ip = decoded.ip, let code = decoded.country_code {
                self?.finish(Result(ip: ip, countryCode: code, countryName: decoded.country, city: decoded.city))
                return
            }
            // Fallback service.
            self?.request(session, "https://api.country.is/") { data in
                if let data,
                   let decoded = try? JSONDecoder().decode(CountryIsResponse.self, from: data),
                   let ip = decoded.ip, let code = decoded.country {
                    self?.finish(Result(ip: ip, countryCode: code, countryName: nil, city: nil))
                } else {
                    self?.finish(nil)
                }
            }
        }
    }

    private func request(_ session: URLSession, _ address: String, completion: @escaping (Data?) -> Void) {
        guard let url = URL(string: address) else { completion(nil); return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        session.dataTask(with: request) { data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            completion(ok ? data : nil)
        }.resume()
    }

    private func finish(_ result: Result?) {
        DispatchQueue.main.async {
            self.isChecking = false
            if let result {
                self.result = result
                AppLog.shared.add("IP check: \(result.summary)")
            } else {
                self.errorMessage = "Couldn't check your IP. Try again in a moment."
                AppLog.shared.add("IP check failed")
            }
        }
    }
}
