/// Splits text into chunks of at most `maximumUnits` UTF-16 units that never
/// split a character, so emoji and combining marks arrive whole.
public enum InsertTextChunker {
    public static let maximumLength = 2_000
    public static let maximumUnits = 20

    public static func chunks(of text: String, maximumUnits: Int = maximumUnits) -> [String] {
        var result: [String] = []
        var current = ""
        var currentUnits = 0
        for character in text {
            let units = character.utf16.count
            if currentUnits + units > maximumUnits, !current.isEmpty {
                result.append(current)
                current = ""
                currentUnits = 0
            }
            current.append(character)
            currentUnits += units
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
