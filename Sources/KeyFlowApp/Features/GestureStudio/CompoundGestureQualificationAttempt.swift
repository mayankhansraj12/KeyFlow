import Foundation

struct CompoundGestureQualificationAttempt: Identifiable, Equatable {
    let id = UUID()
    let expectation: SavedGestureTestExpectation
    let didMatch: Bool
    let wasAmbiguous: Bool

    var passed: Bool {
        !wasAmbiguous && (expectation == .shouldMatch ? didMatch : !didMatch)
    }
}
