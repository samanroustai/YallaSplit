import Foundation

/// Supported Gemini Vision models for receipt extraction.
public enum GeminiModelOption: String, CaseIterable, Codable, Sendable {
    case flashLite35 = "gemini-3.5-flash-lite"
    case flash38 = "gemini-3.8-flash"
    case hydrogen4 = "gemini-4-hydrogen"

    public var displayName: String {
        switch self {
        case .flashLite35:
            return "Gemini 3.5 Flash-Lite (Recommandé — Rapide & Économique)"
        case .flash38:
            return "Gemini 3.8 Flash (Haute précision)"
        case .hydrogen4:
            return "Gemini 4 Hydrogen (Tickets complexes / froissés)"
        }
    }
}

/// Errors produced by `GeminiReceiptService`.
public enum GeminiServiceError: LocalizedError, Equatable, Sendable {
    case missingAPIKey
    case emptyImageData
    case invalidEndpointURL
    case networkFailure(String)
    case httpError(statusCode: Int, message: String)
    case emptyModelResponse
    case malformedReceiptJSON(String)
    case noItemsDetected

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Clé API Gemini manquante. Ajoutez votre clé dans Réglages (icône engrenage en haut à droite)."
        case .emptyImageData:
            return "L'image de la facture est vide ou illisible."
        case .invalidEndpointURL:
            return "URL du service Gemini invalide."
        case .networkFailure(let detail):
            return "Erreur réseau lors de l'appel à Gemini : \(detail)"
        case .httpError(let code, let msg):
            if code == 400 || code == 403 {
                return "Accès Gemini refusé (HTTP \(code)). Vérifiez votre clé API Gemini. Détail : \(msg)"
            } else if code == 429 {
                return "Quota Gemini temporairement atteint (HTTP 429). Réessayez dans quelques secondes."
            }
            return "Erreur serveur Gemini (HTTP \(code)) : \(msg)"
        case .emptyModelResponse:
            return "Gemini n'a renvoyé aucun contenu pour cette photo. Prenez une photo plus nette et bien éclairée."
        case .malformedReceiptJSON(let detail):
            return "Impossible d'interpréter la réponse structurée de Gemini : \(detail)"
        case .noItemsDetected:
            return "Aucun plat ni boisson détecté sur cette image. Assurez-vous que toute la facture est visible."
        }
    }
}

/// Raw JSON DTO returned by Gemini Structured Outputs before UAE normalization.
public struct RawParsedReceiptDTO: Codable, Equatable, Sendable {
    public struct RawItemDTO: Codable, Equatable, Sendable {
        public var name: String
        public var quantity: Double?
        public var unitPrice: Double?
        public var lineTotal: Double
        public var category: String?

        public init(
            name: String,
            quantity: Double? = 1,
            unitPrice: Double? = nil,
            lineTotal: Double,
            category: String? = "food"
        ) {
            self.name = name
            self.quantity = quantity
            self.unitPrice = unitPrice
            self.lineTotal = lineTotal
            self.category = category
        }
    }

    public struct RawDiscountDTO: Codable, Equatable, Sendable {
        public var label: String
        public var amount: Double
        public var percentage: Double?

        public init(label: String, amount: Double, percentage: Double? = nil) {
            self.label = label
            self.amount = amount
            self.percentage = percentage
        }
    }

    public struct RawChargeDTO: Codable, Equatable, Sendable {
        public var kind: String?
        public var label: String
        public var amount: Double
        public var percentage: Double?
        public var isInclusive: Bool?

        public init(
            kind: String? = nil,
            label: String,
            amount: Double,
            percentage: Double? = nil,
            isInclusive: Bool? = false
        ) {
            self.kind = kind
            self.label = label
            self.amount = amount
            self.percentage = percentage
            self.isInclusive = isInclusive
        }
    }

    public var restaurantName: String?
    public var currency: String?
    public var items: [RawItemDTO]
    public var discounts: [RawDiscountDTO]?
    public var charges: [RawChargeDTO]?
    public var printedSubtotal: Double?
    public var printedGrandTotal: Double?

    public init(
        restaurantName: String? = nil,
        currency: String? = "AED",
        items: [RawItemDTO] = [],
        discounts: [RawDiscountDTO]? = nil,
        charges: [RawChargeDTO]? = nil,
        printedSubtotal: Double? = nil,
        printedGrandTotal: Double? = nil
    ) {
        self.restaurantName = restaurantName
        self.currency = currency
        self.items = items
        self.discounts = discounts
        self.charges = charges
        self.printedSubtotal = printedSubtotal
        self.printedGrandTotal = printedGrandTotal
    }
}
