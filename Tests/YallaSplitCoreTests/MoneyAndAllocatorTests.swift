import Foundation
import Testing
#if canImport(YallaSplitCore)
@testable import YallaSplitCore
#else
@testable import YallaSplit
#endif

@Suite("Money & Largest Remainder Allocator Tests")
struct MoneyAndAllocatorTests {

    @Test("Money parsing handles UAE AED, DHS, Arabic symbol, commas, and thousand separators")
    func testMoneyParsingVariants() {
        #expect(Money.parseFils("145.50") == 14_550)
        #expect(Money.parseFils("145,50") == 14_550)
        #expect(Money.parseFils("AED 1,488.40") == 148_840)
        #expect(Money.parseFils("1.488,40 DHS") == 148_840)
        #expect(Money.parseFils("2104.12 د.إ") == 210_412)
        #expect(Money.parseFils("  0.05 ") == 5)
        #expect(Money.parseFils("1,250") == 125_000)
        #expect(Money.parseFils("") == nil)
        #expect(Money.parseFils("abc") == nil)
    }

    @Test("Money formatting produces clean deterministic AED output")
    func testMoneyFormatting() {
        #expect(Money.format(0) == "0.00 AED")
        #expect(Money.format(5) == "0.05 AED")
        #expect(Money.format(14_550) == "145.50 AED")
        #expect(Money.format(210_412) == "2,104.12 AED")
        #expect(Money.format(-30_225) == "-302.25 AED")
        #expect(Money.format(10_020, showPositiveSign: true) == "+100.20 AED")
        #expect(Money.format(9_500, includeCurrency: false) == "95.00")
    }

    @Test("Largest Remainder allocates 100.00 AED across 3 and 8 people with 0-fil loss")
    func testLargestRemainderClassicSplits() {
        let split3 = LargestRemainderAllocator.allocate(total: 10_000, weights: [1, 1, 1])
        #expect(split3 == [3_334, 3_333, 3_333])
        #expect(split3.reduce(0, +) == 10_000)

        let split8 = LargestRemainderAllocator.allocate(total: 10_001, weights: Array(repeating: 1, count: 8))
        #expect(split8.reduce(0, +) == 10_001)
        #expect(split8.filter { $0 == 1_251 }.count == 1)
        #expect(split8.filter { $0 == 1_250 }.count == 7)
    }

    @Test("Zero weights never receive positive remainders when other weights are positive")
    func testZeroWeightExclusion() {
        let allocated = LargestRemainderAllocator.allocate(
            total: 1_000,
            weights: [0, 1, 1, 0, 1]
        )
        #expect(allocated[0] == 0)
        #expect(allocated[3] == 0)
        #expect(allocated.reduce(0, +) == 1_000)
        #expect(allocated == [0, 334, 333, 0, 333])
    }

    @Test("All-zero weights fallback gracefully to equal split without division by zero")
    func testAllZeroWeightsFallback() {
        let allocated = LargestRemainderAllocator.allocate(total: 100, weights: [0, 0, 0])
        #expect(allocated == [34, 33, 33])
        #expect(allocated.reduce(0, +) == 100)
    }

    @Test("Cumulative rounding-bias balancing eliminates first-person penalty across multiple shared dishes")
    func testCumulativeBiasFairness() {
        // 3 friends share 6 identical 10.00 AED (1000 fils) dishes = 60.00 AED total -> each MUST pay exactly 20.00 AED (2000 fils)!
        var runningTotals: [Int64] = [0, 0, 0]
        var bias: [Double] = [0, 0, 0]
        let weights: [Int64] = [1, 1, 1]

        for _ in 0..<6 {
            let shares = LargestRemainderAllocator.allocate(total: 1_000, weights: weights, priorBias: bias)
            #expect(shares.reduce(0, +) == 1_000)
            for i in 0..<3 {
                runningTotals[i] += shares[i]
                bias[i] += Double(shares[i]) - (1000.0 / 3.0)
            }
        }

        #expect(runningTotals == [2_000, 2_000, 2_000])
    }

    @Test("High-value corporate dinner bill (250,000 AED across 19 diners) has zero overflow or rounding drift")
    func testHighValueOverflowSafety() {
        let totalFils: Int64 = 25_000_000 // 250,000.00 AED
        let weights: [Int64] = (1...19).map { Int64($0 * 137) }
        let allocated = LargestRemainderAllocator.allocate(total: totalFils, weights: weights)
        #expect(allocated.count == 19)
        #expect(allocated.reduce(0, +) == totalFils)
        #expect(allocated.allSatisfy { $0 > 0 })
    }

    @Test("Allocation never exceeds bucket weight when total <= sum(weights)")
    func testDiscountCapInvariant() {
        let weights: [Int64] = [1, 3, 7, 19, 101, 9_999]
        let sumWeights = weights.reduce(0, +)
        for total in [0, 1, 2, 5, 30, 131, sumWeights - 1, sumWeights] {
            let result = LargestRemainderAllocator.allocate(total: total, weights: weights)
            #expect(result.reduce(0, +) == total)
            for i in weights.indices {
                #expect(result[i] >= 0)
                #expect(result[i] <= weights[i])
            }
        }
    }
}
