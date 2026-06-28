import Foundation
import WhoopStore

/// Periodically fetches the latest daily metrics and pushes them to a Prometheus Pushgateway.
final class PrometheusPusher {
    private let store: WhoopStore
    private let deviceId: String
    
    init(store: WhoopStore, deviceId: String) {
        self.store = store
        self.deviceId = deviceId
    }
    
    func push(to urlString: String, username: String, password: String, prometheusLabel: String) async {
        guard let url = URL(string: urlString) else { return }
        
        var body = ""
        
        // Use MetricCatalog to drive dynamic discovery
        for descriptor in MetricCatalog.all {
            do {
                // Fetch the latest point for this specific metric
                // We use the preferredSource for this descriptor
                let from = "2000-01-01" 
                let to = "2100-01-01"
                
                // Get the latest metric point from the Store
                let points = try await store.metricSeries(deviceId: descriptor.source, key: descriptor.key, from: from, to: to)
                
                if let latest = points.last {
                    // Prometheus gauge format: name{label="value"} value
                    // Sanitize metric key for Prometheus
                    let metricName = "noop_\(descriptor.key.replacingOccurrences(of: ".", with: "_"))"
                    let deviceLabel = prometheusLabel.isEmpty ? "default" : prometheusLabel
                    // Prometheus labels should not contain special chars. Replacing quotes just in case.
                    let sanitizedLabel = deviceLabel.replacingOccurrences(of: "\"", with: "")
                    body += "\(metricName){device=\"\(sanitizedLabel)\"} \(latest.value)\n"
                }
            } catch {
                NSLog("Failed to fetch metric \(descriptor.key): \(error)")
            }
        }
        
        guard !body.isEmpty else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        
        if !username.isEmpty || !password.isEmpty {
            let authString = "\(username):\(password)"
            if let authData = authString.data(using: .utf8) {
                let authValue = "Basic \(authData.base64EncodedString())"
                request.setValue(authValue, forHTTPHeaderField: "Authorization")
            }
        }
        
        request.httpBody = body.data(using: .utf8)
        
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 {
                NSLog("Successfully pushed metrics to Prometheus.")
            } else {
                NSLog("Failed to push metrics to Prometheus: \(String(describing: response))")
            }
        } catch {
            NSLog("Error pushing metrics: \(error)")
        }
    }
}
