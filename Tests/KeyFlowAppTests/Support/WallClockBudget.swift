import Foundation

/// GitHub-hosted macOS runners are shared virtual machines whose speed varies
/// by tens of percent between runs. When `CI=true`, wall-clock budgets get a
/// fixed threefold allowance; the documented budget still applies everywhere
/// else, and an order-of-magnitude regression fails either way. The core test
/// target has the same rule in its own `WallClockBudget.swift`.
let wallClockBudgetScale: Double = ProcessInfo.processInfo.environment["CI"] == "true" ? 3 : 1

/// The budget to enforce for `duration` on the machine running the tests.
func wallClockBudget(_ duration: Duration) -> Duration {
    duration * wallClockBudgetScale
}

/// Times `body` `runs` times and returns the fastest run, so a busy machine
/// slows some runs while a real regression slows every one.
func fastestWallClockRun(runs: Int, _ body: () throws -> Void) rethrows -> Duration {
    let clock = ContinuousClock()
    var fastest = try clock.measure(body)
    for _ in 1..<max(runs, 1) {
        fastest = min(fastest, try clock.measure(body))
    }
    return fastest
}
