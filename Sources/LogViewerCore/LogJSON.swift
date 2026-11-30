import Foundation

/// Pretty-printing for log messages that carry a JSON object or array.
public enum LogJSON {
    /// Returns the pretty-printed form of a JSON object or array, or nil
    /// when the text is not valid JSON.
    public static func prettyPrinted(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{") || trimmed.hasPrefix("["),
              let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let string = String(data: pretty, encoding: .utf8) else { return nil }
        return string
    }
}
