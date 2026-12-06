// SPDX-License-Identifier: GPL-3.0-or-later
// The second language of a blend: its dictionary (memory-mapped, like the first) and what the user taught the
// keyboard in it. Each language keeps its own learned file.
import Foundation

public final class BlendLanguage {
    public let id: String
    public let dict: MDict
    /// Words learned in this language; saved to its own file.
    public let learned: LearnedData
    let searcher: TrieSearcher

    public init(id: String, dict: MDict, learned: LearnedData = LearnedData()) {
        self.id = id
        self.dict = dict
        self.learned = learned
        searcher = TrieSearcher(dict)
    }
}
