import Foundation

/// A conservative guard against regular expressions that can backtrack
/// catastrophically.
///
/// This guard rejects common cases of repeated groups with variable-length
/// quantifiers or ambiguous alternations. Accepted patterns can still be slow,
/// so treat it as a fast first check. `NSRegularExpression` has no time limit
/// option, but with `.reportProgress` it calls back during a match and stops
/// when asked to; `LogProjection` relies on that to bound each search.
public enum LogRegexSafety {
    /// Limit for explicit patterns, in UTF-16 code units.
    public static let maximumPatternLength = 1024

    public static func isSafe(_ pattern: String) -> Bool {
        guard pattern.utf16.count <= maximumPatternLength else { return false }
        var scanner = Scanner()
        return scanner.scan(pattern)
    }

    private struct Group {
        var hasVariableMatch = false
        var startIndex = 0
    }

    private struct Scanner {
        var groups: [Group] = []
        var inCharacterClass = false
        var escaped = false
        var previousWasQuantifier = false
        var previousWasGroupClose = false
        var previousGroupIsRisky = false

        mutating func scan(_ pattern: String) -> Bool {
            let characters = Array(pattern)
            var index = 0
            while index < characters.count {
                let character = characters[index]
                if escaped {
                    escaped = false
                    index += 1
                    continue
                }
                if inCharacterClass {
                    if character == "\\" { escaped = true }
                    else if character == "]" { inCharacterClass = false }
                    index += 1
                    continue
                }
                switch character {
                case "\\":
                    escaped = true
                    resetAtom()
                case "[":
                    inCharacterClass = true
                    resetAtom()
                case "(":
                    groups.append(Group(startIndex: index))
                    resetAtom()
                case ")":
                    let group = groups.popLast() ?? Group()
                    let ambiguous = hasAmbiguousAlternation(in: characters, open: group.startIndex, close: index)
                    let risky = group.hasVariableMatch || ambiguous
                    if risky { markVariableMatch() }
                    previousWasQuantifier = false
                    previousWasGroupClose = true
                    previousGroupIsRisky = risky
                case "*", "+":
                    if !previousWasQuantifier {
                        if previousWasGroupClose, previousGroupIsRisky { return false }
                        markVariableMatch()
                        previousWasQuantifier = true
                    }
                    previousWasGroupClose = false
                case "?":
                    let opensGroup = index > 0 && characters[index - 1] == "("
                    if !opensGroup && !previousWasQuantifier {
                        // Optionality can vary the enclosing group while
                        // matching the preceding atom at most once.
                        markVariableMatch()
                        previousWasQuantifier = true
                    }
                    previousWasGroupClose = false
                case "{":
                    guard let quantifier = quantifier(in: characters, from: index) else {
                        resetAtom()
                        index += 1
                        continue
                    }
                    if quantifier.mayRepeat, previousWasGroupClose, previousGroupIsRisky { return false }
                    if quantifier.isVariable { markVariableMatch() }
                    previousWasQuantifier = true
                    previousWasGroupClose = false
                    index = quantifier.end
                    continue
                default:
                    resetAtom()
                }
                index += 1
            }
            return true
        }

        private mutating func resetAtom() {
            previousWasQuantifier = false
            previousWasGroupClose = false
            previousGroupIsRisky = false
        }

        private mutating func markVariableMatch() {
            guard !groups.isEmpty else { return }
            groups[groups.count - 1].hasVariableMatch = true
        }

        /// True when a group contains top-level alternation branches where one
        /// branch is a prefix of another, such as `(a|aa)+` or `(ab|a)*`. Those
        /// can backtrack exponentially even though no branch has a quantifier.
        private func hasAmbiguousAlternation(in characters: [Character], open: Int, close: Int) -> Bool {
            let start = contentStart(in: characters, open: open)
            var branches: [String] = []
            var current = ""
            var depth = 0
            var inClass = false
            var escaped = false
            var index = start
            while index < close {
                let character = characters[index]
                if escaped {
                    escaped = false
                    current.append(character)
                } else if inClass {
                    current.append(character)
                    if character == "\\" { escaped = true }
                    else if character == "]" { inClass = false }
                } else {
                    switch character {
                    case "\\":
                        escaped = true
                        current.append(character)
                    case "[":
                        inClass = true
                        current.append(character)
                    case "(":
                        depth += 1
                        current.append(character)
                    case ")":
                        depth -= 1
                        current.append(character)
                    case "|" where depth == 0:
                        branches.append(current)
                        current = ""
                    default:
                        current.append(character)
                    }
                }
                index += 1
            }
            branches.append(current)
            guard branches.count > 1 else { return false }
            if branches.contains("") { return true }
            for index in 0..<branches.count {
                for other in (index + 1)..<branches.count {
                    if branches[index].hasPrefix(branches[other]) || branches[other].hasPrefix(branches[index]) {
                        return true
                    }
                }
            }
            return false
        }

        /// Index just past the group opener: `(`, `(?:`, `(?=`, `(?!`, `(?<=`,
        /// `(?<!`, or a flags prefix such as `(?i)`.
        private func contentStart(in characters: [Character], open: Int) -> Int {
            var index = open + 1
            guard index < characters.count, characters[index] == "?" else { return open + 1 }
            index += 1
            guard index < characters.count else { return index }
            switch characters[index] {
            case ":", "=", "!":
                return index + 1
            case "<":
                if index + 1 < characters.count, characters[index + 1] == "=" || characters[index + 1] == "!" {
                    return index + 2
                }
                return index
            default:
                while index < characters.count, characters[index].isLetter {
                    index += 1
                }
                if index < characters.count, characters[index] == ":" {
                    return index + 1
                }
                return index
            }
        }

        private func quantifier(in characters: [Character], from start: Int)
            -> (end: Int, mayRepeat: Bool, isVariable: Bool)? {
            var index = start + 1
            while index < characters.count, isDigit(characters[index]) { index += 1 }
            guard index > start + 1, index < characters.count else { return nil }
            let lower = characters[(start + 1)..<index].drop(while: { $0 == "0" })
            if characters[index] == "}" {
                return (index, exceedsOne(lower), false)
            }
            guard characters[index] == "," else { return nil }
            index += 1
            let upperStart = index
            while index < characters.count, isDigit(characters[index]) { index += 1 }
            guard index < characters.count, characters[index] == "}" else { return nil }
            if index == upperStart { return (index, true, true) }
            let upper = characters[upperStart..<index].drop(while: { $0 == "0" })
            return (index, exceedsOne(upper), lower != upper)
        }

        private func exceedsOne(_ digits: ArraySlice<Character>) -> Bool {
            digits.count > 1 || (digits.first.map { $0 != "1" } ?? false)
        }

        private func isDigit(_ character: Character) -> Bool {
            character >= "0" && character <= "9"
        }
    }
}
