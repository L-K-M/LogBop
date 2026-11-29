import Foundation

/// A conservative guard against regular expressions that can backtrack
/// catastrophically.
///
/// `NSRegularExpression` has no per-match time limit and a pattern such as
/// `(a+)+b` can run for seconds on a short string. The viewer runs filtering on
/// a worker, but a single unbounded match would still wedge every later query.
/// This guard rejects nested quantifiers, quantified groups whose alternation
/// branches overlap (`(a|aa)+`), and very long patterns. It is deliberately
/// heuristic: it does not promise a hard time bound for every pattern, and a
/// pattern it accepts may still be slow.
public enum LogRegexSafety {
    /// Patterns longer than this are rejected outright.
    public static let maximumPatternLength = 1024

    public static func isSafe(_ pattern: String) -> Bool {
        guard pattern.count <= maximumPatternLength else { return false }
        var scanner = Scanner()
        return scanner.scan(pattern)
    }

    private struct Group {
        var hasQuantifier = false
        var hasAmbiguousAlternation = false
        var startIndex = 0
    }

    private struct Scanner {
        var groups: [Group] = []
        var inCharacterClass = false
        var escaped = false
        var previousWasQuantifier = false
        var previousWasGroupClose = false
        var previousGroupHadQuantifier = false
        var previousGroupHadAmbiguousAlternation = false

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
                    let risky = group.hasQuantifier || group.hasAmbiguousAlternation || ambiguous
                    if risky {
                        // A risky group is itself a quantified-looking atom for
                        // its enclosing group.
                        markQuantifierInCurrentGroup()
                    }
                    if group.hasAmbiguousAlternation || ambiguous {
                        markAmbiguousAlternationInCurrentGroup()
                    }
                    previousWasQuantifier = false
                    previousWasGroupClose = true
                    previousGroupHadQuantifier = risky
                    previousGroupHadAmbiguousAlternation = group.hasAmbiguousAlternation || ambiguous
                case "*", "+":
                    if previousWasQuantifier {
                        // Lazy or possessive modifier, e.g. `*?` or `++`.
                    } else {
                        if previousWasGroupClose, previousGroupHadQuantifier || previousGroupHadAmbiguousAlternation { return false }
                        markQuantifierInCurrentGroup()
                        previousWasQuantifier = true
                    }
                    previousWasGroupClose = false
                case "?":
                    if index > 0 && characters[index - 1] == "(" {
                        // Group opener: `(?:`, `(?=`, `(?!`, `(?<=`, `(?<!`, `(?i)`.
                    } else if previousWasQuantifier {
                        // Lazy or possessive modifier.
                    } else {
                        if previousWasGroupClose, previousGroupHadQuantifier || previousGroupHadAmbiguousAlternation { return false }
                        markQuantifierInCurrentGroup()
                        previousWasQuantifier = true
                    }
                    previousWasGroupClose = false
                case "{":
                    guard let end = quantifierEnd(in: characters, from: index) else {
                        resetAtom()
                        index += 1
                        continue
                    }
                    if previousWasGroupClose, previousGroupHadQuantifier || previousGroupHadAmbiguousAlternation { return false }
                    markQuantifierInCurrentGroup()
                    previousWasQuantifier = true
                    previousWasGroupClose = false
                    index = end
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
            previousGroupHadQuantifier = false
            previousGroupHadAmbiguousAlternation = false
        }

        private mutating func markQuantifierInCurrentGroup() {
            guard !groups.isEmpty else { return }
            groups[groups.count - 1].hasQuantifier = true
        }

        private mutating func markAmbiguousAlternationInCurrentGroup() {
            guard !groups.isEmpty else { return }
            groups[groups.count - 1].hasAmbiguousAlternation = true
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
            let trimmed = branches.map { $0.trimmingCharacters(in: .whitespaces) }
            guard !trimmed.contains("") else { return true }
            for index in 0..<trimmed.count {
                for other in (index + 1)..<trimmed.count {
                    if trimmed[index].hasPrefix(trimmed[other]) || trimmed[other].hasPrefix(trimmed[index]) {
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

        /// Index of the `}` closing a `{m}`, `{m,}` or `{m,n}` quantifier.
        private func quantifierEnd(in characters: [Character], from start: Int) -> Int? {
            var index = start + 1
            var lower = 0
            while index < characters.count, isDigit(characters[index]) {
                index += 1
                lower += 1
            }
            if lower == 0 {
                // `{,n}` is accepted by some engines.
                guard index < characters.count, characters[index] == "," else { return nil }
                index += 1
                var upper = 0
                while index < characters.count, isDigit(characters[index]) {
                    index += 1
                    upper += 1
                }
                guard upper > 0, index < characters.count, characters[index] == "}" else { return nil }
                return index
            }
            if index < characters.count, characters[index] == "," {
                index += 1
                while index < characters.count, isDigit(characters[index]) {
                    index += 1
                }
            }
            guard index < characters.count, characters[index] == "}" else { return nil }
            return index
        }

        private func isDigit(_ character: Character) -> Bool {
            character >= "0" && character <= "9"
        }
    }
}
