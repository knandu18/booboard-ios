// SPDX-License-Identifier: GPL-3.0-or-later
// Decides which typed words may be remembered (same rules as the Android app's learn_filter.dart). The point is to
// never store anything that looks like a secret: passwords, tokens, keys, numbers, IDs.
import Foundation

public enum LearnFilter {
    private static let wordShape = try! NSRegularExpression(pattern: "^\\p{L}[\\p{L}\\p{M}'\\-]*$")
    private static let latinVowels: Set<Character> = Set("aeiouyàáâãäåèéêëìíîïòóôõöùúûüýÿ")

    /// True when [word] is plain word-like text that is safe to learn. Rejects digits and symbols, camelCase and long
    /// all-caps tokens, very short or very long tokens, runs of one repeated letter, implausible consonant clusters
    /// and high-entropy letter soup.
    public static func isLearnable(_ word: String) -> Bool {
        let w = word.replacingOccurrences(of: "’", with: "'")
        let scalars = Array(w.unicodeScalars)
        let length = scalars.count
        if length < 2 || length > 24 { return false }
        let range = NSRange(w.startIndex..., in: w)
        if wordShape.firstMatch(in: w, range: range) == nil { return false }
        if w.hasSuffix("'") || w.hasSuffix("-") { return false }

        var upper = 0, lower = 0, run = 1, consonantRun = 0, maxConsonantRun = 0
        var previous: Character?
        var distinct = Set<Unicode.Scalar>()
        for scalar in scalars {
            let ch = Character(scalar)
            let isUpper = ch.isUppercase
            let isLower = ch.isLowercase
            if isUpper { upper += 1 }
            if isLower { lower += 1 }
            // camelCase: a capital right after a lower-case letter.
            if isUpper, let p = previous, p.isLowercase { return false }
            run = previous == ch ? run + 1 : 1
            if run >= 4 { return false }
            previous = ch
            distinct.insert(scalar)
            let isLatin = scalar.value < 0x250
            if isLatin && (isLower || isUpper) {
                let lowerCh = Character(String(ch).lowercased())
                if latinVowels.contains(lowerCh) {
                    consonantRun = 0
                } else {
                    consonantRun += 1
                    maxConsonantRun = max(maxConsonantRun, consonantRun)
                }
            }
        }
        if upper > 1 && lower == 0 && length > 6 { return false }
        if maxConsonantRun >= 6 { return false }
        if length >= 10 && Double(distinct.count) / Double(length) > 0.78 { return false }
        return true
    }
}
