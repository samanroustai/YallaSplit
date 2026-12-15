import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Abstraction over HTTP execution so unit tests can verify every Gemini request/response path deterministically without network flakiness.
public protocol HTTPTransport: Sendable {
    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Default `URLSession` transport used on iPhone in production.
public struct URLSessionHTTPTransport: HTTPTransport {
    private let timeoutInterval: TimeInterval

    public init(timeoutInterval: TimeInterval = 45) {
        self.timeoutInterval = timeoutInterval
    }

    public func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var configuredRequest = request
        configuredRequest.timeoutInterval = timeoutInterval

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: configuredRequest)
        } catch {
            throw GeminiServiceError.networkFailure(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw GeminiServiceError.networkFailure("Réponse HTTP invalide.")
        }
        return (data, http)
    }
}

/// Official Google Gemini Vision service configured with Structured Outputs (`responseSchema`)
/// specifically tuned for Dubai & UAE restaurant bills.
public struct GeminiReceiptService: Sendable {
    private let transport: any HTTPTransport
    private let baseURLString: String

    public init(
        transport: any HTTPTransport = URLSessionHTTPTransport(),
        baseURLString: String = "https://generativelanguage.googleapis.com/v1beta/models"
    ) {
        self.transport = transport
        self.baseURLString = baseURLString
    }

    /// Analyzes a JPEG/PNG image of a restaurant receipt using Gemini Vision and returns a normalized `BillReceipt`.
    public func analyzeReceiptImage(
        imageData: Data,
        mimeType: String = "image/jpeg",
        apiKey: String,
        model: String = GeminiModelOption.flashLite35.rawValue
    ) async throws -> BillReceipt {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiServiceError.missingAPIKey
        }
        guard !imageData.isEmpty else {
            throw GeminiServiceError.emptyImageData
        }

        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? GeminiModelOption.flashLite35.rawValue
            : model.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let endpointURL = URL(string: "\(baseURLString)/\(cleanModel):generateContent") else {
            throw GeminiServiceError.invalidEndpointURL
        }

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")

        let payload = buildRequestPayload(base64Image: imageData.base64EncodedString(), mimeType: mimeType)
        request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])

        let (responseData, httpResponse) = try await transport.perform(request)

        guard (200...299).contains(httpResponse.statusCode) else {
            let apiMessage = Self.extractAPIErrorMessage(from: responseData)
            throw GeminiServiceError.httpError(statusCode: httpResponse.statusCode, message: apiMessage)
        }

        let jsonText = try Self.extractCandidateJSONText(from: responseData)
        return try Self.decodeAndNormalizeReceipt(fromJSONText: jsonText)
    }

    /// Lightweight connectivity & key validity test used in the Settings screen ("Tester la clé Gemini").
    public func verifyAPIKey(
        apiKey: String,
        model: String = GeminiModelOption.flashLite35.rawValue
    ) async throws -> Bool {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiServiceError.missingAPIKey
        }
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? GeminiModelOption.flashLite35.rawValue
            : model.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let endpointURL = URL(string: "\(baseURLString)/\(cleanModel):generateContent") else {
            throw GeminiServiceError.invalidEndpointURL
        }

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")

        let pingPayload: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": "Reply with OK"]
                    ]
                ]
            ],
            "generationConfig": [
                "maxOutputTokens": 8,
                "temperature": 0.0
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: pingPayload, options: [])
        let (data, http) = try await transport.perform(request)
        guard (200...299).contains(http.statusCode) else {
            let msg = Self.extractAPIErrorMessage(from: data)
            throw GeminiServiceError.httpError(statusCode: http.statusCode, message: msg)
        }
        return true
    }

    /// Decodes a JSON string (stripping markdown fences if any) into `RawParsedReceiptDTO` and runs UAE normalization.
    public static func decodeAndNormalizeReceipt(fromJSONText rawText: String) throws -> BillReceipt {
        let cleaned = stripMarkdownCodeFences(rawText)
        guard let data = cleaned.data(using: .utf8) else {
            throw GeminiServiceError.malformedReceiptJSON("Encodage UTF-8 invalide.")
        }

        let dto: RawParsedReceiptDTO
        do {
            dto = try JSONDecoder().decode(RawParsedReceiptDTO.self, from: data)
        } catch {
            throw GeminiServiceError.malformedReceiptJSON(error.localizedDescription)
        }

        return try ReceiptNormalizer.normalize(dto)
    }

    // MARK: - Internal Helpers

    private func buildRequestPayload(base64Image: String, mimeType: String) -> [String: Any] {
        let systemInstructionText = """
        You are an expert financial receipt parser specialized in Dubai and UAE restaurant bills (English, Arabic, and French).
        Extract every food, beverage, dessert, or shisha item accurately from the receipt image.

        CRITICAL RULES FOR UAE RECEIPTS:
        1. `lineTotal` on each item MUST be the TOTAL extended price for that entire line (quantity * unitPrice) BEFORE bottom-line discounts and exclusive taxes. NEVER output the single-unit price in `lineTotal` when `quantity > 1`.
        2. Do NOT include Subtotal, Total, Change, Cash, Visa/Mastercard tender lines, or zero-priced cooking modifiers (like "Medium Well 0.00") as items.
        3. Put ALL discounts, promotions, Entertainer 2-for-1, Zomato Gold, Careem DineOut, Fazaa, Esaad, or voucher deductions into `discounts` with a positive `amount` in AED.
        4. Put ALL taxes and fees (Dubai 7% Municipality Fee, 10% Service Charge, 5% UAE VAT, DIFC / Tourism Fee) into `charges`:
           - Set `isInclusive = true` ONLY if the receipt explicitly states that tax/VAT is ALREADY INCLUDED in the item prices (e.g. "VAT 5% Included", "Prices are inclusive of all taxes") so adding it would double-count.
           - Set `isInclusive = false` if the tax/fee is ADDED on top of the item subtotal to reach the final total.
        5. Always extract `printedSubtotal` (items subtotal before bottom-line discounts/taxes if printed) and `printedGrandTotal` (final total amount payable printed on the bill, excluding handwritten tips).
        6. Default currency in Dubai is "AED" (convert "DHS" or "د.إ" to "AED").
        """

        let responseSchema: [String: Any] = [
            "type": "OBJECT",
            "properties": [
                "restaurantName": ["type": "STRING"],
                "currency": ["type": "STRING"],
                "items": [
                    "type": "ARRAY",
                    "items": [
                        "type": "OBJECT",
                        "properties": [
                            "name": ["type": "STRING"],
                            "quantity": ["type": "NUMBER"],
                            "unitPrice": ["type": "NUMBER"],
                            "lineTotal": ["type": "NUMBER"],
                            "category": [
                                "type": "STRING",
                                "enum": ["food", "drink", "dessert", "shisha", "other"]
                            ]
                        ],
                        "required": ["name", "lineTotal"]
                    ]
                ],
                "discounts": [
                    "type": "ARRAY",
                    "items": [
                        "type": "OBJECT",
                        "properties": [
                            "label": ["type": "STRING"],
                            "amount": ["type": "NUMBER"],
                            "percentage": ["type": "NUMBER"]
                        ],
                        "required": ["label", "amount"]
                    ]
                ],
                "charges": [
                    "type": "ARRAY",
                    "items": [
                        "type": "OBJECT",
                        "properties": [
                            "kind": [
                                "type": "STRING",
                                "enum": ["municipality_fee", "service_charge", "vat", "tourism_difc_fee", "other_fee"]
                            ],
                            "label": ["type": "STRING"],
                            "amount": ["type": "NUMBER"],
                            "percentage": ["type": "NUMBER"],
                            "isInclusive": ["type": "BOOLEAN"]
                        ],
                        "required": ["label", "amount", "isInclusive"]
                    ]
                ],
                "printedSubtotal": ["type": "NUMBER"],
                "printedGrandTotal": ["type": "NUMBER"]
            ],
            "required": ["items"]
        ]

        return [
            "systemInstruction": [
                "parts": [
                    ["text": systemInstructionText]
                ]
            ],
            "contents": [
                [
                    "parts": [
                        [
                            "inlineData": [
                                "mimeType": mimeType,
                                "data": base64Image
                            ]
                        ],
                        [
                            "text": "Extract the complete restaurant bill into the required JSON schema."
                        ]
                    ]
                ]
            ],
            "generationConfig": [
                "temperature": 0.0,
                "responseMimeType": "application/json",
                "responseSchema": responseSchema
            ]
        ]
    }

    internal static func extractCandidateJSONText(from data: Data) throws -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let firstCandidate = candidates.first,
              let content = firstCandidate["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw GeminiServiceError.emptyModelResponse
        }

        // Concatenate non-thought text parts (Gemini 2.5 thinking models may include thought parts with `thought: true`)
        var collectedTexts: [String] = []
        for part in parts {
            if let isThought = part["thought"] as? Bool, isThought {
                continue
            }
            if let text = part["text"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                collectedTexts.append(text)
            }
        }

        let joined = collectedTexts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !joined.isEmpty else {
            throw GeminiServiceError.emptyModelResponse
        }
        return joined
    }

    internal static func extractAPIErrorMessage(from data: Data) -> String {
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = root["error"] as? [String: Any],
           let message = err["message"] as? String {
            return message
        }
        if let raw = String(data: data.prefix(300), encoding: .utf8), !raw.isEmpty {
            return raw
        }
        return "Erreur inconnue"
    }

    internal static func stripMarkdownCodeFences(_ text: String) -> String {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("```") {
            if let firstNewline = trimmed.firstIndex(of: "\n") {
                trimmed = String(trimmed[trimmed.index(after: firstNewline)...])
            }
            if trimmed.hasSuffix("```") {
                trimmed = String(trimmed.dropLast(3))
            }
        }
        return trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
