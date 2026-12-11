import Testing

@testable import KeyFlowCore

@Suite("Safe start policy")
struct SafeStartPolicyTests {
    @Test("Two unfinished launches in a row start the next one paused")
    func twoUnhealthyLaunches() {
        var ledger = LaunchHealthLedger()
        var decision = SafeStartPolicy.beginLaunch(ledger)
        #expect(!decision.startPaused)
        ledger = decision.ledger
        decision = SafeStartPolicy.beginLaunch(ledger)
        #expect(!decision.startPaused)
        #expect(decision.ledger.consecutiveUnhealthyLaunches == 1)
        decision = SafeStartPolicy.beginLaunch(decision.ledger)
        #expect(decision.startPaused)
        #expect(decision.ledger.consecutiveUnhealthyLaunches == 2)
    }

    @Test("A healthy run clears the count, and a normal quit is not unhealthy")
    func recovery() {
        let unhealthy = LaunchHealthLedger(consecutiveUnhealthyLaunches: 3, launchInProgress: true)
        #expect(SafeStartPolicy.markHealthy(unhealthy) == LaunchHealthLedger())
        let quit = SafeStartPolicy.markQuit(LaunchHealthLedger(consecutiveUnhealthyLaunches: 1, launchInProgress: true))
        #expect(!quit.launchInProgress)
        let next = SafeStartPolicy.beginLaunch(quit)
        #expect(next.ledger.consecutiveUnhealthyLaunches == 1)
        #expect(!next.startPaused)
        #expect(
            SafeStartPolicy.beginLaunch(LaunchHealthLedger(consecutiveUnhealthyLaunches: 100, launchInProgress: true))
                .ledger.consecutiveUnhealthyLaunches == 100)
    }
}
