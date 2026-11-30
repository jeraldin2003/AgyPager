import Foundation

public enum ToolStepSanitizer {
    public static let maxLength = 120

    public static func sanitizedForTransport(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let singleLine = raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !singleLine.isEmpty else { return nil }
        if singleLine.count <= maxLength {
            return singleLine
        }
        let prefix = singleLine.prefix(maxLength - 1)
        return "\(prefix)…"
    }
}
