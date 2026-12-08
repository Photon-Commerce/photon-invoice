// Extract structured data from invoices using the Photon Commerce API.
//
// Submits an invoice (PDF, image, Word, HTML, or email) and returns 100+
// structured fields including vendor, line items, amounts, PO numbers,
// due dates, GL codes, payment terms, and bank details.
// 25+ languages supported; handwriting, stamps, and tables handled.
//
// Processing times (Managed Agents):
//   Trial accounts:  up to 24 hours
//   Production:      5 minutes to 24 hours
//
// AI extraction (seconds, no Managed Agents):
//   Contact support@photoncommerce.com to activate.
//   Once active, submit to /api/v4 instead of /api/pro.
//
// Requires: Swift 5.5+, Foundation (URLSession)
//
// Docs:    https://apidocs.photoncommerce.com
// Sandbox: https://sandbox-api.photoncommerce.com/api/v4/register (20 free calls)

import Foundation

// Credentials — all four headers are required.
// Get yours from the dashboard at app.photoncommerce.com
let clientID  = "YOUR_CLIENT_ID"
let username  = "YOUR_USERNAME"
let apiKey    = "YOUR_API_KEY"
let password  = "YOUR_PASSWORD"
let secretKey = "YOUR_SECRET_KEY"

// Sandbox: https://sandbox-api.photoncommerce.com  (20 free calls, no card needed)
// Production: https://api.photoncommerce.com
let baseURL = "https://sandbox-api.photoncommerce.com"

func authHeaders() -> [String: String] {
    return [
        "CLIENT-ID":     clientID,
        "AUTHORIZATION": "apikey \(username):\(apiKey)",
        "PASSWORD":      password,
        "SECRET-KEY":    secretKey,
    ]
}

/// Submit an invoice for extraction. Returns the photon_key for result retrieval.
/// Supply either fileURL (local file) or docURL (publicly accessible document URL).
func submitInvoice(
    fileURL: URL? = nil,
    docURL: String? = nil,
    webhookURL: String? = nil,
    authToken: String? = nil,
    id: String? = nil,
    subaccount: String? = nil,
    pageStart: Int? = nil,
    pageEnd: Int? = nil
) async throws -> String {
    guard fileURL != nil || docURL != nil else {
        throw NSError(domain: "PhotonError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Provide either fileURL or docURL."])
    }

    // For AI extraction (seconds), replace /api/pro with /api/v4 — contact support@photoncommerce.com to activate.
    var components = URLComponents(string: "\(baseURL)/api/pro")!
    var queryItems = [URLQueryItem(name: "doctype", value: "invoice")]
    if let docURL      { queryItems.append(URLQueryItem(name: "url",         value: docURL)) }
    if let webhookURL  { queryItems.append(URLQueryItem(name: "webhook_url", value: webhookURL)) }
    if let authToken   { queryItems.append(URLQueryItem(name: "auth_token",  value: authToken)) }
    if let id          { queryItems.append(URLQueryItem(name: "ID",          value: id)) }
    if let subaccount  { queryItems.append(URLQueryItem(name: "subaccount",  value: subaccount)) }
    if let pageStart   { queryItems.append(URLQueryItem(name: "page_start",  value: "\(pageStart)")) }
    if let pageEnd     { queryItems.append(URLQueryItem(name: "page_end",    value: "\(pageEnd)")) }
    components.queryItems = queryItems

    var request = URLRequest(url: components.url!)
    request.httpMethod = "POST"
    for (k, v) in authHeaders() { request.setValue(v, forHTTPHeaderField: k) }

    if let fileURL {
        let boundary = "PhotonBoundary\(Int.random(in: 1_000_000...9_999_999))"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let fileData = try Data(contentsOf: fileURL)
        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"pdf\"; filename=\"\(fileURL.lastPathComponent)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
        body.append(fileData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body
    }

    let (data, _) = try await URLSession.shared.data(for: request)
    let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    return json["photon_key"] as! String
}

/// Retrieve the extracted JSON for a submitted invoice.
func fetchResult(photonKey: String) async throws -> [String: Any] {
    var request = URLRequest(url: URL(string: "\(baseURL)/api/v4/json?photon_key=\(photonKey)")!)
    for (k, v) in authHeaders() { request.setValue(v, forHTTPHeaderField: k) }
    let (data, _) = try await URLSession.shared.data(for: request)
    let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    return json["data"] as? [String: Any] ?? [:]
}

/// Poll until the extraction is complete and return the result.
func waitForResult(photonKey: String, pollInterval: UInt64 = 20, timeout: TimeInterval = 3600) async throws -> [String: Any] {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        let result = try await fetchResult(photonKey: photonKey)
        let status = result["Status"] as? String ?? ""
        if !status.isEmpty && status != "pending" && status != "processing" { return result }
        print("  Status: \(status.isEmpty ? "pending" : status) — retrying in \(pollInterval)s...")
        try await Task.sleep(nanoseconds: pollInterval * 1_000_000_000)
    }
    throw NSError(domain: "PhotonError", code: 2, userInfo: [NSLocalizedDescriptionKey: "Extraction not complete after \(timeout)s"])
}

// Run
Task {
    do {
        // --- Option A: submit from a local file ---
        let photonKey = try await submitInvoice(fileURL: URL(fileURLWithPath: "invoice.pdf"))

        // --- Option B: submit via a publicly accessible URL ---
        // let photonKey = try await submitInvoice(docURL: "https://example.com/invoice.pdf")

        print("Submitted. photon_key: \(photonKey)")
        print("Waiting for extraction to complete...")

        // Poll until ready (or pass webhookURL to submitInvoice to receive a callback instead)
        let result = try await waitForResult(photonKey: photonKey)

        print("\n--- Invoice Data ---")
        print("Vendor:        \(result["Vendor_Name"] ?? "")")
        print("Invoice No:    \(result["Invoice_Number"] ?? "")")
        print("Invoice Date:  \(result["Date"] ?? "")")
        print("Due Date:      \(result["Due_Date"] ?? "")")
        print("PO Number:     \(result["PO_Number"] ?? "")")
        print("Subtotal:      \(result["Subtotal"] ?? "")")
        print("Tax:           \(result["Tax"] ?? "")")
        print("Total:         \(result["Total"] ?? "") \(result["Currency_Code"] ?? "")")
        print("Payment Terms: \(result["Payment_Terms"] ?? "")")

        print("\n--- Line Items ---")
        if let items = result["Line_Items"] as? [[String: Any]] {
            for item in items {
                print("  Line \(item["Line"] ?? ""): \(item["Description"] ?? "") — Qty \(item["QTY"] ?? "") x \(item["Price"] ?? "") = \(item["Amount"] ?? "")")
            }
        }
    } catch {
        print("Error: \(error)")
    }
}

RunLoop.main.run(until: Date(timeIntervalSinceNow: 7200))
