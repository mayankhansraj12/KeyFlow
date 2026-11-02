import Foundation
import KeyFlowCore

extension GestureArbitrationUpdate {
    var committedID: UUID? {
        switch self {
        case let .committed(summary), let .changed(summary): summary.id
        default: nil
        }
    }

    var endedID: UUID? {
        if case let .ended(summary) = self { return summary.id }
        return nil
    }

    var isCancellation: Bool {
        if case .cancelled = self { return true }
        return false
    }

    var isNoMatch: Bool {
        if case .noMatch = self { return true }
        return false
    }
}
