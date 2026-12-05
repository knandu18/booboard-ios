// SPDX-License-Identifier: GPL-3.0-or-later
// Error-tolerant search over the dictionary trie (a port of the Android app's trie_search.dart).
//
// The typed keys are matched against the trie with up to [maxEdits] edits: a neighbouring key, a stray key, a
// missing key (cheap when it doubles a letter or is an apostrophe) and two keys swapped. Branch-and-bound on the
// cost keeps the walk small. Nodes reached after all typed keys are words or prefixes; for prefixes the best
// completions are taken best-first using each subtree's best frequency.

struct SearchCosts {
    var maxEdits = 2
    var budget = 7.0
    var editPenalty = 0.8
    var firstLetterPenalty = 1.6
    var insertion = 3.4
    var doubledInsertion = 1.0
    var deletion = 4.0
    var doubledDeletion = 0.9
    var transposition = 1.6
    var vowelSubstitution = 2.2
    var apostropheOmission = 0.3
    var completionPerChar = 0.2
}

struct SearchCandidate {
    let id: Int
    var cost: Double
    var edits: Int
    var isCompletion: Bool
    var extraChars: Int
}

final class TrieSearcher {
    private static let apostrophe = 0x27
    private static let vowels = [0x61, 0x65, 0x69, 0x6F, 0x75]

    let dict: MDict
    let costs: SearchCosts

    private var typed: [Int] = []
    private var pos: [PositionCandidates] = []
    private var found: [Int: SearchCandidate] = [:]
    private var completionBudget = 8

    // Completion min-heap on key.
    private var heap: [(key: Int, item: Int, depth: Int)] = []

    init(_ dict: MDict, costs: SearchCosts = SearchCosts()) {
        self.dict = dict
        self.costs = costs
    }

    func search(_ typed: [Int], _ positions: [PositionCandidates], maxCompletions: Int = 8) -> [Int: SearchCandidate] {
        self.typed = typed
        self.pos = positions
        found = [:]
        completionBudget = maxCompletions
        walk(dict.rootNode, 0, 0, 0, 0)
        return found
    }

    private func add(_ id: Int, _ cost: Double, _ edits: Int, _ completion: Bool, _ extra: Int) {
        if let old = found[id], old.cost <= cost { return }
        found[id] = SearchCandidate(id: id, cost: cost, edits: edits, isCompletion: completion, extraChars: extra)
    }

    private static func isVowel(_ c: Int) -> Bool { c == 0x61 || c == 0x65 || c == 0x69 || c == 0x6F || c == 0x75 }

    private func walk(_ node: Int, _ i: Int, _ cost: Double, _ edits: Int, _ prevChar: Int) {
        let c = costs
        if i == typed.count {
            reachedEnd(node, cost, edits)
            return
        }
        let here = pos[i]
        let typedChar = typed[i]
        let firstExtra = i == 0 ? c.firstLetterPenalty : 0

        // Match, or a neighbouring key.
        for k in 0..<here.chars.count {
            let ch = here.chars[k]
            let child = dict.findChild(node, ch)
            if child < 0 { continue }
            let isEdit = ch != typedChar
            let ne = edits + (isEdit ? 1 : 0)
            if ne > c.maxEdits { continue }
            var nc = cost + here.costs[k]
            if isEdit { nc += c.editPenalty + firstExtra }
            if nc > c.budget { continue }
            walk(child, i + 1, nc, ne, ch)
        }

        // Vowels are often confused with each other ("seperate", "definately").
        if Self.isVowel(typedChar) && edits < c.maxEdits {
            let nc = cost + c.vowelSubstitution + c.editPenalty + firstExtra
            if nc <= c.budget {
                for v in Self.vowels where v != typedChar && !here.chars.contains(v) {
                    let child = dict.findChild(node, v)
                    if child >= 0 { walk(child, i + 1, nc, edits + 1, v) }
                }
            }
        }

        // Free apostrophe omission: "dont" -> "don't".
        let apos = dict.findChild(node, Self.apostrophe)
        if apos >= 0 && typedChar != Self.apostrophe {
            let nc = cost + c.apostropheOmission
            if nc <= c.budget { walk(apos, i, nc, edits, Self.apostrophe) }
        }

        if edits >= c.maxEdits { return }

        // Stray key: skip the typed character.
        let doubled = i > 0 && typedChar == typed[i - 1]
        let ins = cost + (doubled ? c.doubledInsertion : c.insertion) + c.editPenalty + firstExtra
        if ins <= c.budget { walk(node, i + 1, ins, edits + 1, prevChar) }

        // Two keys in the wrong order.
        if i + 1 < typed.count && typed[i + 1] != typedChar {
            let first = dict.findChild(node, typed[i + 1])
            if first >= 0 {
                let second = dict.findChild(first, typedChar)
                if second >= 0 {
                    let nc = cost + here.ownCost + pos[i + 1].ownCost + c.transposition + c.editPenalty + firstExtra
                    if nc <= c.budget { walk(second, i + 2, nc, edits + 1, typedChar) }
                }
            }
        }

        // Missing key: the word has a letter the user did not type.
        let count = dict.childCount(node)
        for j in 0..<count {
            let ch = dict.childChar(node, j)
            if ch == Self.apostrophe { continue }
            let nc = cost + (ch == prevChar ? c.doubledDeletion : c.deletion) + c.editPenalty + firstExtra
            if nc > c.budget { continue }
            walk(dict.childNode(node, j), i, nc, edits + 1, ch)
        }
    }

    private func reachedEnd(_ node: Int, _ cost: Double, _ edits: Int) {
        if dict.isTerminal(node) { add(dict.wordIdOf(node), cost, edits, false, 0) }
        if edits <= 1 && cost <= 5.0 && dict.childCount(node) > 0 { complete(node, cost, edits) }
    }

    // MARK: - Completions

    private func complete(_ node: Int, _ cost: Double, _ edits: Int) {
        heap.removeAll(keepingCapacity: true)
        pushChildren(node, 1)
        var emitted = 0
        while !heap.isEmpty && emitted < completionBudget {
            let top = pop()
            let n = top.item >> 1
            if top.item & 1 == 1 {
                add(dict.wordIdOf(n), cost + costs.completionPerChar * Double(top.depth), edits, true, top.depth)
                emitted += 1
                continue
            }
            if dict.isTerminal(n) { push(dict.qOfNode(n), (n << 1) | 1, top.depth) }
            pushChildren(n, top.depth + 1)
        }
    }

    private func pushChildren(_ node: Int, _ depth: Int) {
        for j in 0..<dict.childCount(node) {
            let child = dict.childNode(node, j)
            push(dict.bestQ(child), child << 1, depth)
        }
    }

    private func push(_ key: Int, _ item: Int, _ depth: Int) {
        heap.append((key, item, depth))
        var i = heap.count - 1
        while i > 0 {
            let parent = (i - 1) >> 1
            if heap[parent].key <= key { break }
            heap.swapAt(i, parent)
            i = parent
        }
    }

    private func pop() -> (key: Int, item: Int, depth: Int) {
        let top = heap[0]
        let last = heap.removeLast()
        if heap.isEmpty { return top }
        heap[0] = last
        var i = 0
        while true {
            var child = 2 * i + 1
            if child >= heap.count { break }
            if child + 1 < heap.count && heap[child + 1].key < heap[child].key { child += 1 }
            if heap[child].key >= heap[i].key { break }
            heap.swapAt(i, child)
            i = child
        }
        return top
    }
}
