import Foundation

/// Searches an entry's text for a user's regular expression and gives up
/// when the search is cancelled or one field runs past its time budget.
///
/// `LogRegexSafety` cannot reject every pattern that backtracks badly, and
/// nothing outside ICU can interrupt a running match. With `.reportProgress`,
/// though, ICU calls the enumeration block while it scans and backtracks, and
/// setting `stop` there ends the match.
struct LogRegexEvaluator {
    enum Outcome {
        case matched
        case notMatched
        case cancelled
        case timedOut
    }

    /// ICU reports progress about once per character scanned and periodically
    /// while it backtracks. Reading the clock on every callback would cost
    /// more than the scan itself.
    private static let callbacksPerCheck = 64

    let regex: NSRegularExpression
    /// How long the search of one header or detail line may take.
    let fieldBudget: Duration

    /// Searches the header and detail lines that `query` covers, in order,
    /// until one matches or the search is interrupted.
    func outcome(for entry: LogEntry, query: LogQuery, isCancelled: () -> Bool) -> Outcome {
        var outcome = Outcome.notMatched
        // Returning true ends the field loop at a match or an interruption.
        _ = query.matchesSearchText(in: entry) { field in
            outcome = self.outcome(in: field, isCancelled: isCancelled)
            return outcome != .notMatched
        }
        return outcome
    }

    private func outcome(in field: String, isCancelled: () -> Bool) -> Outcome {
        let deadline = ContinuousClock.now + fieldBudget
        var outcome = Outcome.notMatched
        var callbacks = 0
        // swift-corelibs-foundation declares the block as escaping, although
        // it is only called during the enumeration.
        withoutActuallyEscaping(isCancelled) { isCancelled in
            regex.enumerateMatches(in: field, options: .reportProgress,
                                   range: NSRange(field.startIndex..., in: field)) { match, _, stop in
                if match != nil {
                    outcome = .matched
                    stop.pointee = true
                    return
                }
                callbacks += 1
                guard callbacks.isMultiple(of: Self.callbacksPerCheck) else { return }
                if isCancelled() {
                    outcome = .cancelled
                    stop.pointee = true
                } else if ContinuousClock.now >= deadline {
                    outcome = .timedOut
                    stop.pointee = true
                }
            }
        }
        return outcome
    }
}
