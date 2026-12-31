import Foundation

/// Airlie Home's auto-brightness: the screen level for the room's light.
///
/// The curve is Microsoft's default for Windows 11 adaptive brightness, its
/// bucketed ambient light response. Each bucket maps a lux range to a share of
/// the user's own brightness, the baseline: 10% of it in the dark, all of it
/// in a room lit by daylight, and more in sunlight. Here each bucket becomes a
/// point at the middle of its range on a log scale, and the share runs
/// straight between points in log lux.
///
/// The baseline is `ShellSettings.autoBrightnessLevel`, 1 by default, which
/// puts a typical lit room (about 130 lux) at 55% and daylight at full. As on
/// Windows, moving the brightness slider moves the baseline
/// (`baseline(learnedFrom:lux:)`), so the whole curve goes up or down with it.
///
/// The level is the iPad's brightness slider, which like Windows' percentage
/// is spaced by how bright it looks rather than in nits.
enum AutoBrightnessCurve {
    /// Microsoft's table: lowest lux, highest lux and share of the baseline.
    /// Past 100% the screen gets brighter than the baseline in sunlight, up to full.
    static let buckets: [(minimumLux: Double, maximumLux: Double, share: Double)] = [
        (0, 10, 0.10),
        (5, 50, 0.25),
        (15, 100, 0.40),
        (60, 300, 0.55),
        (150, 400, 0.70),
        (250, 650, 0.85),
        (350, 2000, 1.00),
        (1000, 7000, 1.15),
        (5000, 10000, 1.30),
    ]

    /// Each bucket's middle on a log scale (a 0 lux bottom counts as 1 lux).
    static let points: [(lux: Double, share: Double)] = buckets.map { bucket in
        ((max(bucket.minimumLux, 1) * bucket.maximumLux).squareRoot(), bucket.share)
    }

    /// How far the baseline goes: a fifth of the standard curve to twice it.
    static let baselines: ClosedRange<Double> = 0.2...2

    /// The level for `lux` with the user's `baseline`, at most full.
    static func level(lux: Double, baseline: Double = 1) -> Double {
        min(1, share(lux: lux) * min(max(baseline, baselines.lowerBound), baselines.upperBound))
    }

    /// The baseline that puts the curve at `value` for `lux`. Full brightness
    /// only says the curve is at least that high, since the slider ends there:
    /// in sunlight the standard curve asks for more than full already, and
    /// pushing the slider to the top there must not lower it elsewhere.
    static func baseline(learnedFrom value: Double, lux: Double, current: Double) -> Double {
        var baseline = value / share(lux: lux)
        if value >= 0.99 { baseline = max(baseline, current) }
        return min(max(baseline, baselines.lowerBound), baselines.upperBound)
    }

    /// The baseline's share for `lux`.
    static func share(lux: Double) -> Double {
        guard let first = points.first, let last = points.last else { return 1 }
        if lux <= first.lux { return first.share }
        if lux >= last.lux { return last.share }
        let x = log10(lux)
        for (low, high) in zip(points, points.dropFirst()) where lux <= high.lux {
            let t = (x - log10(low.lux)) / (log10(high.lux) - log10(low.lux))
            return low.share + (high.share - low.share) * t
        }
        return last.share
    }
}
