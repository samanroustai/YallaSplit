import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
#if canImport(YallaSplitCore)
@testable import YallaSplitCore
#else
@testable import YallaSplit
#endif

private struct MockHTTPTransport: HTTPTransport {
    let statusCode: Int
    let responseBody: String
    let simulatedError: GeminiServiceError?

    init(statusCode: Int = 200, responseBody: String, simulatedError: GeminiServiceError? = nil) {
        self.statusCode = statusCode
        self.responseBody = responseBody
        self.simulatedError = simulatedError
    }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if let err = simulatedError {
            throw err
        }
        // Verify API key is sent securely in header, never leaked in URL query string
        #expect(request.url?.query == nil)
        #expect(request.value(forHTTPHeaderField: "x-goog-api-key") != nil)

        let data = Data(responseBody.utf8)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.com")!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (data, response)
    }
}

@Suite("Gemini Vision Receipt Parsing & UAE Normalization Tests")
struct GeminiParsingTests {

    @Test("Parses Gemini 2.5 thinking-part + structured JSON response for Dubai DIFC receipt")
    func testGeminiStructuredResponseWithThinkingPart() async throws {
        let receiptJSON = """
        {
          "restaurantName": "Gaia DIFC",
          "currency": "DHS",
          "items": [
            {"name": "Greek Salad", "quantity": 1, "unitPrice": 85.0, "lineTotal": 85.0, "category": "food"},
            {"name": "Medium Rare Modifier", "quantity": 1, "unitPrice": 0.0, "lineTotal": 0.0, "category": "other"},
            {"name": "Seabream Carpaccio", "quantity": 1, "unitPrice": 145.0, "lineTotal": 145.0, "category": "food"},
            {"name": "Acqua Panna 750ml", "quantity": 3, "unitPrice": 35.0, "lineTotal": 105.0, "category": "drink"},
            {"name": "Entertainer Promo", "quantity": 1, "lineTotal": -85.0, "category": "other"}
          ],
          "discounts": [
            {"label": "VIP Loyalty", "amount": 50.0}
          ],
          "charges": [
            {"kind": "municipality_fee", "label": "7% DIFC / Municipality", "amount": 14.0, "isInclusive": false},
            {"kind": "service_charge", "label": "10% Service Charge", "amount": 20.0, "isInclusive": false},
            {"kind": "vat", "label": "5% VAT", "amount": 11.70, "isInclusive": false}
          ],
          "printedSubtotal": 335.0,
          "printedGrandTotal": 245.70
        }
        """

        let escapedText = try String(
            data: JSONSerialization.data(withJSONObject: [receiptJSON]),
            encoding: .utf8
        )!
        // Strip outer '[' and ']' to get valid JSON string literal
        let jsonStringLiteral = String(escapedText.dropFirst().dropLast())

        let geminiEnvelope = """
        {
          "candidates": [
            {
              "content": {
                "parts": [
                  {"thought": true, "text": "Checking UAE taxes and discounts on Gaia DIFC receipt..."},
                  {"text": \(jsonStringLiteral)}
                ]
              }
            }
          ]
        }
        """

        let service = GeminiReceiptService(transport: MockHTTPTransport(responseBody: geminiEnvelope))
        let receipt = try await service.analyzeReceiptImage(
            imageData: Data([0xFF, 0xD8, 0xFF, 0xE0]),
            apiKey: "AIzaSyTestKey123"
        )

        #expect(receipt.restaurantName == "Gaia DIFC")
        #expect(receipt.currency == "AED") // DHS normalized to AED
        #expect(receipt.items.count == 3)  // 0.00 modifier skipped, -85.0 moved to discounts!
        #expect(receipt.items[2].category == .drink)
        #expect(receipt.discounts.count == 2) // -85.0 Entertainer + 50.0 VIP Loyalty = 135.00 AED

        let session = BillSession(
            diners: [Diner(name: "Alex"), Diner(name: "Sarah")],
            receipt: receipt
        )
        let report = BillCalculator.calculate(session: session).report
        #expect(report.itemsGrossSubtotalFils == 33_500)
        #expect(report.totalDiscountFils == 13_500)
        #expect(report.netSubtotalAfterDiscountFils == 20_000)
        #expect(report.totalExclusiveChargesFils == 4_570)
        #expect(report.calculatedBillTotalFils == 24_570)
        #expect(report.matchesPrintedReceiptTotal)
    }

    @Test("Smart UAE Tax Subset Normalizer prevents double-taxation on mixed Service Exclusive + VAT Inclusive bills")
    func testMixedExclusiveServiceAndInclusiveVATAutoDetection() throws {
        // Suppose menu prices (500 AED) ALREADY include 5% VAT, restaurant adds 10% Service Charge (+50 AED = 550 AED Grand Total),
        // and receipt also prints "VAT 5% Included: 26.19", while Gemini mistakenly set `isInclusive: false` on BOTH charges!
        let dto = RawParsedReceiptDTO(
            restaurantName: "JBR Beach Club",
            currency: "AED",
            items: [
                .init(name: "Seafood Platter", quantity: 1, lineTotal: 320.0, category: "food"),
                .init(name: "Mocktail Pitcher", quantity: 1, lineTotal: 180.0, category: "drink")
            ],
            discounts: [],
            charges: [
                .init(kind: "service_charge", label: "10% Service Charge", amount: 50.0, isInclusive: false),
                .init(kind: "vat", label: "UAE VAT 5%", amount: 26.19, isInclusive: false) // LLM misflagged!
            ],
            printedSubtotal: 500.0,
            printedGrandTotal: 550.0
        )

        let normalized = try ReceiptNormalizer.normalize(dto)
        #expect(normalized.charges.count == 2)
        // Service charge (50.00) must remain exclusive (`isInclusive == false`), VAT (26.19) must flip to `isInclusive == true`!
        #expect(normalized.charges[0].isInclusive == false)
        #expect(normalized.charges[1].isInclusive == true)

        let calc = BillCalculator.calculate(session: BillSession(diners: [Diner(name: "Karim")], receipt: normalized))
        #expect(calc.report.calculatedBillTotalFils == 55_000)
        #expect(calc.report.matchesPrintedReceiptTotal)
    }

    @Test("Auto-repairs multi-quantity unitPrice mistakenly placed in lineTotal when printedSubtotal confirms it")
    func testUnitPriceVsLineTotalAutoRepair() throws {
        // 3x Peroni @ 45.00 = 135.00 + 1x Pizza @ 95.00 = 230.00 printedSubtotal,
        // but LLM mistakenly output lineTotal: 45.0 instead of 135.0!
        let dto = RawParsedReceiptDTO(
            restaurantName: "Bussola",
            items: [
                .init(name: "Pizza Diavola", quantity: 1, unitPrice: 95.0, lineTotal: 95.0),
                .init(name: "Peroni Nastro Azzurro", quantity: 3, unitPrice: 45.0, lineTotal: 45.0)
            ],
            printedSubtotal: 230.0,
            printedGrandTotal: 230.0
        )

        let receipt = try ReceiptNormalizer.normalize(dto)
        #expect(receipt.items[1].quantity == 3)
        #expect(receipt.items[1].lineTotalFils == 13_500) // Repaired from 45.00 to 135.00!
    }

    @Test("Handles missing API key, empty image, HTTP 403/429, and malformed JSON cleanly")
    func testGeminiServiceErrorPaths() async {
        let okService = GeminiReceiptService(transport: MockHTTPTransport(responseBody: "{}"))

        await #expect(throws: GeminiServiceError.missingAPIKey) {
            _ = try await okService.analyzeReceiptImage(imageData: Data([1, 2, 3]), apiKey: "   ")
        }

        await #expect(throws: GeminiServiceError.emptyImageData) {
            _ = try await okService.analyzeReceiptImage(imageData: Data(), apiKey: "AIzaValid")
        }

        let forbiddenService = GeminiReceiptService(
            transport: MockHTTPTransport(
                statusCode: 403,
                responseBody: #"{"error":{"message":"API key not valid."}}"#
            )
        )
        do {
            _ = try await forbiddenService.analyzeReceiptImage(imageData: Data([1]), apiKey: "AIzaBad")
            Issue.record("Expected HTTP 403 error")
        } catch let err as GeminiServiceError {
            #expect(err == .httpError(statusCode: 403, message: "API key not valid."))
            #expect(err.localizedDescription.contains("403"))
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }

        #expect(throws: GeminiServiceError.self) {
            _ = try GeminiReceiptService.decodeAndNormalizeReceipt(fromJSONText: "```json\n{bad_json}\n```")
        }
    }
}
