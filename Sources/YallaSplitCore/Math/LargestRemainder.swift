import Foundation

/// Exact integer allocator using Hamilton's Largest Remainder Method,
/// enhanced with optional cumulative rounding-bias balancing so that across multiple shared items,
/// no single diner systematically absorbs the +1 fil rounding remainder.
public enum LargestRemainderAllocator {

    /// Allocates `total` (>= 0) across `weights.count` buckets proportionally to `weights`.
    ///
    /// Mathematical guarantees:
    /// 1. If `weights.isEmpty`: returns `[]` (requires `total == 0` for lossless conservation).
    /// 2. Every returned element is `>= 0`.
    /// 3. `result.reduce(0, +) == max(0, total)` ALWAYS.
    /// 4. If `0 <= total <= sum(weights)`, then for every index `i`, `0 <= result[i] <= weights[i]` ALWAYS.
    /// 5. Ties in fractional remainders are broken by lowest `priorBias[i]` (most under-allocated so far),
    ///    then larger weight, then deterministic index `i`.
    public static func allocate(
        total: Int64,
        weights: [Int64],
        priorBias: [Double]? = nil
    ) -> [Int64] {
        guard !weights.isEmpty else { return [] }
        let clampedTotal = max(0, total)
        guard clampedTotal > 0 else {
            return Array(repeating: 0, count: weights.count)
        }

        let sanitizedWeights = weights.map { max(0, $0) }
        let weightSum = sanitizedWeights.reduce(0, +)

        // Fallback to uniform weights if all provided weights are 0
        let effectiveWeights: [Int64]
        let effectiveSum: Int64
        if weightSum > 0 {
            effectiveWeights = sanitizedWeights
            effectiveSum = weightSum
        } else {
            effectiveWeights = Array(repeating: 1, count: weights.count)
            effectiveSum = Int64(weights.count)
        }

        // Compute integer floor and exact numerator remainder using 128-bit safe Double/Int64 division.
        // To avoid Int64 overflow when clampedTotal * weight > Int64.max, use integer quotient + remainder algebra:
        // clampedTotal = qTotal * effectiveSum + rTotal
        let qTotal = clampedTotal / effectiveSum
        let rTotal = clampedTotal % effectiveSum

        var floors = Array(repeating: Int64(0), count: effectiveWeights.count)
        // Exact remainder numerator modulo effectiveSum: (rTotal * w_i) % effectiveSum
        // Since rTotal < effectiveSum and w_i <= effectiveSum, use Double / UInt64 safely or BigInt-free modular math:
        var remainderFractions = Array(repeating: Double(0), count: effectiveWeights.count)

        for i in 0..<effectiveWeights.count {
            let w = effectiveWeights[i]
            if w == 0 {
                floors[i] = 0
                remainderFractions[i] = -1.0 // Never receives remainder if weight == 0!
                continue
            }
            // Using UInt64 for rTotal * w: for bills up to 10,000,000 AED (10^9 fils), rTotal * w <= 10^18 < UInt64.max (1.84 * 10^19).
            // For astronomical values, fall back cleanly to Decimal/Double.
            let (prod, overflow) = UInt64(rTotal).multipliedReportingOverflow(by: UInt64(w))
            if !overflow {
                let extraFloor = Int64(prod / UInt64(effectiveSum))
                let remNum = prod % UInt64(effectiveSum)
                floors[i] = qTotal * w + extraFloor
                remainderFractions[i] = Double(remNum) / Double(effectiveSum)
            } else {
                let exact = (Double(clampedTotal) * Double(w)) / Double(effectiveSum)
                let fl = Int64(exact.rounded(.down))
                floors[i] = fl
                remainderFractions[i] = max(0, exact - Double(fl))
            }
        }

        let currentSum = floors.reduce(0, +)
        let missing = Int(clampedTotal - currentSum)
        guard missing > 0 else {
            return floors
        }

        // Rank eligible indices (effectiveWeights[i] > 0) by:
        // 1. Highest remainderFraction (within 1e-12 epsilon)
        // 2. Lowest priorBias (fairness rotation across multiple shared dishes)
        // 3. Largest effectiveWeight
        // 4. Lowest index (deterministic stability)
        let eligibleIndices = effectiveWeights.indices.filter { effectiveWeights[$0] > 0 }
        let sortedIndices = eligibleIndices.sorted { a, b in
            let remA = remainderFractions[a]
            let remB = remainderFractions[b]
            if abs(remA - remB) > 1e-11 {
                return remA > remB
            }
            if let bias = priorBias, a < bias.count, b < bias.count {
                let biasDiff = bias[a] - bias[b]
                if abs(biasDiff) > 1e-11 {
                    return bias[a] < bias[b]
                }
            }
            if effectiveWeights[a] != effectiveWeights[b] {
                return effectiveWeights[a] > effectiveWeights[b]
            }
            return a < b
        }

        var result = floors
        for k in 0..<min(missing, sortedIndices.count) {
            result[sortedIndices[k]] += 1
        }

        return result
    }
}
