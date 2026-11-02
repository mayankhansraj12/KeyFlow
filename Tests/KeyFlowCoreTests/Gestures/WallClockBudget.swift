import Foundation

/// Times `body` `runs` times and returns the fastest run.
///
/// `performanceBudget` tests compare wall-clock time with a budget, so they
/// must measure the code rather than the machine. Parallel tests, other
/// processes, and a cold first run slow some runs; a real regression slows
/// every run, the fastest included. Each test keeps its documented budget and
/// splits its work into several short runs.
func fastestWallClockRun(runs: Int, _ body: () throws -> Void) rethrows -> Duration {
    let clock = ContinuousClock()
    var fastest = try clock.measure(body)
    for _ in 1..<max(runs, 1) {
        fastest = min(fastest, try clock.measure(body))
    }
    return fastest
}
