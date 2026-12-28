import Foundation

/// Decides which windows match what the user typed.
///
/// Every word has to occur somewhere in the app name or the title, in any order,
/// so "git saf" finds a GitHub page in Safari. Case and accents do not matter.
public struct SearchQuery: Sendable {
    private let words: [String]

    public init(_ text: String) {
        words = Self.fold(text).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// An empty query matches everything.
    public func matches(appName: String, title: String) -> Bool {
        guard !words.isEmpty else { return true }
        let text = Self.fold(appName + " " + title)
        return words.allSatisfy(text.contains)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            // The dotless i is a letter of its own rather than an accented one,
            // so folding leaves it alone.
            .replacingOccurrences(of: "ı", with: "i")
    }
}
