import Foundation

public enum GestureFrameValidationError: Error, Equatable, Sendable {
    case invalidSequence
    case invalidTimestamp
    case tooManyContacts(Int)
    case duplicateContactIdentifier
    case invalidPosition
}

public struct GestureFrameContact: Equatable, Sendable {
    public let identifier: Int32
    public let position: NormalizedPoint

    public init(identifier: Int32, position: NormalizedPoint) {
        self.identifier = identifier
        self.position = position
    }
}

public struct GestureFrame: Equatable, Sendable {
    public static let minimumContactCount = 1
    public static let maximumContactCount = 5
    public static let supportedContactCounts = minimumContactCount...maximumContactCount
    /// Digitizers report contacts at the very edge slightly outside 0...1.
    /// Positions within this margin are clamped onto the surface; anything
    /// farther out is still rejected as invalid.
    public static let edgePositionTolerance = 0.05

    public let sequence: UInt64
    public let timestamp: TimeInterval
    public let contacts: [GestureFrameContact]

    public init(
        sequence: UInt64,
        timestamp: TimeInterval,
        contacts: [GestureFrameContact]
    ) throws {
        guard sequence > 0 else { throw GestureFrameValidationError.invalidSequence }
        guard timestamp.isFinite, timestamp >= 0 else {
            throw GestureFrameValidationError.invalidTimestamp
        }
        guard contacts.count <= Self.maximumContactCount else {
            throw GestureFrameValidationError.tooManyContacts(contacts.count)
        }
        var validated: [GestureFrameContact] = []
        validated.reserveCapacity(contacts.count)
        for (index, contact) in contacts.enumerated() {
            guard
                !contacts[..<index].contains(where: {
                    $0.identifier == contact.identifier
                })
            else { throw GestureFrameValidationError.duplicateContactIdentifier }
            guard let position = Self.surfacePosition(contact.position) else {
                throw GestureFrameValidationError.invalidPosition
            }
            validated.append(
                position == contact.position
                    ? contact : GestureFrameContact(identifier: contact.identifier, position: position)
            )
        }
        self.sequence = sequence
        self.timestamp = timestamp
        self.contacts = validated
    }

    private static func surfacePosition(_ position: NormalizedPoint) -> NormalizedPoint? {
        guard position.x.isFinite, position.y.isFinite else { return nil }
        let accepted = -edgePositionTolerance...(1 + edgePositionTolerance)
        guard accepted.contains(position.x), accepted.contains(position.y) else { return nil }
        return position.clamped
    }
}
