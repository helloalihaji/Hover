import Foundation
import SQLite3

enum DictionaryDirection: String, Codable, Sendable, Equatable {
    case enToFa = "en"
    case faToEn = "fa"

    var badgeTitle: String {
        switch self {
        case .enToFa: return "EN → FA"
        case .faToEn: return "FA → EN"
        }
    }
}

struct RecentDictionaryItem: Identifiable, Codable, Sendable, Equatable {
    var id: String { "\(direction.rawValue):\(word.lowercased())" }
    let word: String
    let preview: String
    let direction: DictionaryDirection
    let updatedAt: Date
}

enum DictionaryMatchKind: Sendable, Equatable {
    case exact
    case lemma(String)
    case prefix
    case fuzzy
}

struct EnglishDefinition: Sendable, Hashable {
    let pos: String
    let text: String
}

struct DictionaryExample: Sendable, Hashable {
    let text: String
    let translation: String
}

struct DictionaryEntry: Identifiable, Sendable, Equatable {
    let id: Int
    let direction: DictionaryDirection
    let word: String
    let pronunciation: String
    let partOfSpeech: String
    let tier: Int
    let meanings: [String]
    let englishDefinitions: [EnglishDefinition]
    let examples: [DictionaryExample]
    var matchKind: DictionaryMatchKind

    var badgeLabel: String {
        switch direction {
        case .faToEn:
            return "FA → EN"
        case .enToFa:
            if !meanings.isEmpty && !englishDefinitions.isEmpty {
                return "EN → FA · EN"
            } else if !englishDefinitions.isEmpty {
                return "EN → EN"
            } else {
                return "EN → FA"
            }
        }
    }
}

struct DictionaryLookupResult: Sendable, Equatable {
    let query: String
    let direction: DictionaryDirection
    let primary: DictionaryEntry?
    let didYouMean: Bool
    let related: [DictionaryEntry]

    static let empty = DictionaryLookupResult(
        query: "",
        direction: .enToFa,
        primary: nil,
        didYouMean: false,
        related: []
    )
}

enum DictionaryNormalizer {
    private static let persianCharMap: [Character: Character] = [
        "\u{064A}": "ی", "\u{0649}": "ی", "\u{0626}": "ی", "\u{06CC}": "ی",
        "\u{0643}": "ک", "\u{06A9}": "ک",
        "\u{0629}": "ه", "\u{06C0}": "ه", "\u{06D5}": "ه",
        "\u{0624}": "و",
        "\u{0622}": "ا", "\u{0623}": "ا", "\u{0625}": "ا", "\u{0671}": "ا"
    ]

    private static let persianPhoneticMap: [Character: String] = [
        "ط": "ت",
        "ث": "س", "ص": "س",
        "ذ": "ز", "ض": "ز", "ظ": "ز",
        "غ": "ق",
        "ح": "ه",
        "ع": "ا",
        "ء": ""
    ]

    static func containsPersian(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            if (0x0600...0x06FF).contains(scalar.value) {
                return true
            }
        }
        return false
    }

    static func detectDirection(_ text: String) -> DictionaryDirection {
        containsPersian(text) ? .faToEn : .enToFa
    }

    static func collapseRepeats(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        var prev: Character?
        for ch in text where ch != prev {
            result.append(ch)
            prev = ch
        }
        return result
    }

    static func normalizePersian(_ text: String) -> (norm: String, compact: String, phonetic: String) {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "\u{200C}", with: " ")

        var cleanedScalars = String.UnicodeScalarView()
        for scalar in lower.unicodeScalars {
            let v = scalar.value
            if (0x064B...0x065F).contains(v) || v == 0x0670 || v == 0x0640
                || v == 0x200D || v == 0x200E || v == 0x200F {
                continue
            }
            cleanedScalars.append(scalar)
        }

        var mapped = ""
        for ch in String(cleanedScalars) {
            mapped.append(persianCharMap[ch] ?? ch)
        }

        let norm = mapped.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var compact = ""
        for ch in norm {
            if ch.isLetter || ch.isNumber {
                compact.append(ch)
            }
        }

        var phonRaw = ""
        for ch in compact {
            if let rep = persianPhoneticMap[ch] {
                phonRaw.append(rep)
            } else {
                phonRaw.append(ch)
            }
        }
        let phonetic = collapseRepeats(phonRaw)
        return (norm, compact, phonetic)
    }

    static func normalizeEnglish(_ text: String) -> (norm: String, compact: String, phonetic: String) {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")

        let norm = lower.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var compact = ""
        var lettersOnly = ""
        for scalar in norm.unicodeScalars {
            if (0x61...0x7A).contains(scalar.value) {
                let c = Character(scalar)
                compact.append(c)
                lettersOnly.append(c)
            } else if (0x30...0x39).contains(scalar.value) {
                compact.append(Character(scalar))
            }
        }

        guard !lettersOnly.isEmpty else {
            return (norm, compact, compact)
        }

        var p = lettersOnly
        for (prefix, repl) in [("kn", "n"), ("wr", "r"), ("wh", "w"), ("ps", "s"), ("gn", "n")] {
            if p.hasPrefix(prefix) {
                p = repl + p.dropFirst(prefix.count)
                break
            }
        }
        if p.hasSuffix("mb") {
            p.removeLast()
        }
        let replacements: [(String, String)] = [
            ("ght", "t"), ("ph", "f"), ("tion", "shn"), ("sion", "shn"),
            ("cian", "shn"), ("ture", "chr"), ("sch", "sk"), ("tch", "ch"),
            ("dge", "j"), ("dg", "j"), ("ck", "k"), ("qu", "kw"),
            ("ce", "se"), ("ci", "si"), ("cy", "sy")
        ]
        for (src, dst) in replacements {
            p = p.replacingOccurrences(of: src, with: dst)
        }
        p = p.replacingOccurrences(of: "sh", with: "1")
            .replacingOccurrences(of: "ch", with: "2")
            .replacingOccurrences(of: "c", with: "k")
            .replacingOccurrences(of: "x", with: "ks")
            .replacingOccurrences(of: "z", with: "s")
            .replacingOccurrences(of: "1", with: "sh")
            .replacingOccurrences(of: "2", with: "ch")

        guard let firstChar = p.first else {
            return (norm, compact, compact)
        }
        let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y"]
        let head = vowels.contains(firstChar) ? "a" : String(firstChar)
        var tail = ""
        for ch in p.dropFirst() where !vowels.contains(ch) && ch != "h" {
            tail.append(ch)
        }
        let phonetic = collapseRepeats(head + tail)
        return (norm, compact, phonetic)
    }

    static func lemmaCandidates(for compact: String, direction: DictionaryDirection) -> [String] {
        var out: [String] = []
        switch direction {
        case .enToFa:
            let irregulars: [String: String] = [
                "went": "go", "gone": "go", "saw": "see", "seen": "see",
                "bought": "buy", "thought": "think", "brought": "bring",
                "taught": "teach", "caught": "catch", "wrote": "write",
                "written": "write", "spoke": "speak", "spoken": "speak",
                "took": "take", "taken": "take", "gave": "give", "given": "give",
                "children": "child", "mice": "mouse", "teeth": "tooth",
                "feet": "foot", "men": "man", "women": "woman",
                "better": "good", "best": "good", "worse": "bad", "worst": "bad"
            ]
            if let irr = irregulars[compact] { out.append(irr) }
            if compact.count > 4, compact.hasSuffix("ies") {
                out.append(String(compact.dropLast(3)) + "y")
            }
            if compact.count > 4, compact.hasSuffix("es") {
                out.append(String(compact.dropLast(2)))
            }
            if compact.count > 3, compact.hasSuffix("s"), !compact.hasSuffix("ss") {
                out.append(String(compact.dropLast()))
            }
            if compact.count > 5, compact.hasSuffix("ing") {
                let stem = String(compact.dropLast(3))
                out.append(stem)
                out.append(stem + "e")
                if stem.count >= 3 {
                    let chars = Array(stem)
                    if chars[chars.count - 1] == chars[chars.count - 2] {
                        out.append(String(chars.dropLast()))
                    }
                }
            }
            if compact.count > 4, compact.hasSuffix("ed") {
                let stem = String(compact.dropLast(2))
                out.append(stem)
                out.append(String(compact.dropLast(1)))
                if stem.hasSuffix("i") {
                    out.append(String(stem.dropLast()) + "y")
                }
                if stem.count >= 3 {
                    let chars = Array(stem)
                    if chars[chars.count - 1] == chars[chars.count - 2] {
                        out.append(String(chars.dropLast()))
                    }
                }
            }
            if compact.count > 5, compact.hasSuffix("est") {
                let stem = String(compact.dropLast(3))
                out.append(stem)
                if stem.hasSuffix("i") { out.append(String(stem.dropLast()) + "y") }
            }
            if compact.count > 4, compact.hasSuffix("er") {
                let stem = String(compact.dropLast(2))
                out.append(stem)
                if stem.hasSuffix("i") { out.append(String(stem.dropLast()) + "y") }
            }
            if compact.count > 4, compact.hasSuffix("ly") {
                let stem = String(compact.dropLast(2))
                out.append(stem)
                if stem.hasSuffix("i") { out.append(String(stem.dropLast()) + "y") }
            }
        case .faToEn:
            for suffix in ["ترین", "های", "مان", "تان", "شان", "ها", "تر", "ان", "ات", "یی", "ای"] {
                if compact.count > suffix.count + 2, compact.hasSuffix(suffix) {
                    out.append(String(compact.dropLast(suffix.count)))
                }
            }
            for suffix in ["م", "ت", "ش"] {
                if compact.count > 4, compact.hasSuffix(suffix) {
                    out.append(String(compact.dropLast()))
                }
            }
        }
        var seen: Set<String> = [compact]
        return out.filter { seen.insert($0).inserted }
    }

    /// Optimal String Alignment (Damerau-Levenshtein) distance where adjacent transposition costs 1.
    static func editDistance(_ a: String, _ b: String) -> Int {
        if a == b { return 0 }
        let s1 = Array(a)
        let s2 = Array(b)
        let n = s1.count
        let m = s2.count
        if n == 0 { return m }
        if m == 0 { return n }
        if abs(n - m) > 6 { return abs(n - m) }

        var prev2 = [Int](repeating: 0, count: m + 1)
        var prev1 = Array(0...m)
        var curr = [Int](repeating: 0, count: m + 1)

        for i in 1...n {
            curr[0] = i
            for j in 1...m {
                let cost = (s1[i - 1] == s2[j - 1]) ? 0 : 1
                var best = min(
                    prev1[j] + 1,
                    curr[j - 1] + 1,
                    prev1[j - 1] + cost
                )
                if i > 1, j > 1, s1[i - 1] == s2[j - 2], s1[i - 2] == s2[j - 1] {
                    best = min(best, prev2[j - 2] + 1)
                }
                curr[j] = best
            }
            prev2 = prev1
            prev1 = curr
        }
        return prev1[m]
    }
}

actor DictionaryEngine {
    static let shared = DictionaryEngine()

    private var db: OpaquePointer?
    private let databaseURL: URL?
    private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(databaseURL: URL? = nil) {
        self.databaseURL = databaseURL ?? Self.resolveDefaultDatabaseURL()
    }

    private static func resolveDefaultDatabaseURL() -> URL? {
        if let bundled = Bundle.main.url(forResource: "dictionary", withExtension: "sqlite"),
           FileManager.default.fileExists(atPath: bundled.path) {
            return bundled
        }
        let cwdCandidate = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/dictionary.sqlite")
        if FileManager.default.fileExists(atPath: cwdCandidate.path) {
            return cwdCandidate
        }
        let sourceRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/dictionary.sqlite")
        if FileManager.default.fileExists(atPath: sourceRoot.path) {
            return sourceRoot
        }
        return nil
    }

    private func ensureOpen() -> OpaquePointer? {
        if let db { return db }
        guard let url = databaseURL else { return nil }
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        if sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK, let handle {
            sqlite3_exec(handle, "PRAGMA cache_size = -16000;", nil, nil, nil)
            self.db = handle
            return handle
        }
        if let handle { sqlite3_close(handle) }
        return nil
    }

    private struct RawRow: Hashable {
        let id: Int
        let dir: DictionaryDirection
        let word: String
        let compact: String
        let phonetic: String
        let pron: String
        let pos: String
        let tier: Int
        let meanings: [String]
        let englishDefinitions: [EnglishDefinition]
        let examples: [DictionaryExample]

        func toEntry(kind: DictionaryMatchKind) -> DictionaryEntry {
            DictionaryEntry(
                id: id,
                direction: dir,
                word: word,
                pronunciation: pron,
                partOfSpeech: pos,
                tier: tier,
                meanings: meanings,
                englishDefinitions: englishDefinitions,
                examples: examples,
                matchKind: kind
            )
        }
    }

    func lookup(_ rawQuery: String, maxRelated: Int = 6) -> DictionaryLookupResult {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        let direction = DictionaryNormalizer.detectDirection(trimmed)
        guard let db = ensureOpen() else {
            return DictionaryLookupResult(query: trimmed, direction: direction, primary: nil, didYouMean: false, related: [])
        }

        let keys = direction == .faToEn
            ? DictionaryNormalizer.normalizePersian(trimmed)
            : DictionaryNormalizer.normalizeEnglish(trimmed)
        guard !keys.compact.isEmpty else {
            return DictionaryLookupResult(query: trimmed, direction: direction, primary: nil, didYouMean: false, related: [])
        }

        // 1. Exact compact match
        let exactRows = queryRows(
            db: db,
            sql: "SELECT id, word, compact, phonetic, pron, pos, tier, meanings, en_defs, examples FROM entries WHERE dir = ? AND compact = ? ORDER BY tier ASC, length(word) ASC LIMIT 4",
            binds: [direction.rawValue, keys.compact],
            direction: direction
        )
        let sortedExact = exactRows.sorted { lhs, rhs in
            let lExact = lhs.word.caseInsensitiveCompare(trimmed) == .orderedSame
            let rExact = rhs.word.caseInsensitiveCompare(trimmed) == .orderedSame
            if lExact != rExact { return lExact }
            if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
            return lhs.word.count < rhs.word.count
        }

        // 2. Lemma fallback if no exact match
        var lemmaMatch: DictionaryEntry?
        if sortedExact.isEmpty {
            for lemma in DictionaryNormalizer.lemmaCandidates(for: keys.compact, direction: direction) {
                let rows = queryRows(
                    db: db,
                    sql: "SELECT id, word, compact, phonetic, pron, pos, tier, meanings, en_defs, examples FROM entries WHERE dir = ? AND compact = ? ORDER BY tier ASC LIMIT 1",
                    binds: [direction.rawValue, lemma],
                    direction: direction
                )
                if let first = rows.first {
                    lemmaMatch = first.toEntry(kind: .lemma(first.word))
                    break
                }
            }
        }

        // 3. Prefix completions
        let prefixUpper = keys.compact + "\u{FFFF}"
        let prefixRows = queryRows(
            db: db,
            sql: "SELECT id, word, compact, phonetic, pron, pos, tier, meanings, en_defs, examples FROM entries WHERE dir = ? AND compact > ? AND compact < ? ORDER BY tier ASC, length(compact) ASC LIMIT 12",
            binds: [direction.rawValue, keys.compact, prefixUpper],
            direction: direction
        )

        // If exact or lemma found, return immediately with clean prefix/variant related entries
        if let topExact = sortedExact.first {
            var seen: Set<Int> = [topExact.id]
            var rel: [DictionaryEntry] = []
            for r in sortedExact.dropFirst() where seen.insert(r.id).inserted {
                rel.append(r.toEntry(kind: .exact))
            }
            for r in prefixRows where seen.insert(r.id).inserted && rel.count < maxRelated {
                rel.append(r.toEntry(kind: .prefix))
            }
            return DictionaryLookupResult(
                query: trimmed,
                direction: direction,
                primary: topExact.toEntry(kind: .exact),
                didYouMean: false,
                related: rel
            )
        }

        if let lemmaMatch {
            var seen: Set<Int> = [lemmaMatch.id]
            var rel: [DictionaryEntry] = []
            for r in prefixRows where seen.insert(r.id).inserted && rel.count < maxRelated {
                rel.append(r.toEntry(kind: .prefix))
            }
            return DictionaryLookupResult(
                query: trimmed,
                direction: direction,
                primary: lemmaMatch,
                didYouMean: false,
                related: rel
            )
        }

        // 4. Fuzzy + Phonetic + FTS5 Trigram candidate gathering
        var pool: [Int: RawRow] = [:]
        for r in prefixRows { pool[r.id] = r }

        if !keys.phonetic.isEmpty {
            let phonExact = queryRows(
                db: db,
                sql: "SELECT id, word, compact, phonetic, pron, pos, tier, meanings, en_defs, examples FROM entries WHERE dir = ? AND phonetic = ? ORDER BY tier ASC, length(compact) ASC LIMIT 25",
                binds: [direction.rawValue, keys.phonetic],
                direction: direction
            )
            for r in phonExact { pool[r.id] = r }

            if keys.phonetic.count >= 2 {
                let phonUpper = keys.phonetic + "\u{FFFF}"
                let phonPref = queryRows(
                    db: db,
                    sql: "SELECT id, word, compact, phonetic, pron, pos, tier, meanings, en_defs, examples FROM entries WHERE dir = ? AND phonetic > ? AND phonetic < ? ORDER BY tier ASC, length(compact) ASC LIMIT 15",
                    binds: [direction.rawValue, keys.phonetic, phonUpper],
                    direction: direction
                )
                for r in phonPref { pool[r.id] = r }
            }
        }

        if let ftsExpr = Self.trigramMatchExpression(for: keys.compact) {
            let triRows = queryRows(
                db: db,
                sql: """
                WITH top_fts AS (
                    SELECT rowid FROM entries_trigram
                    WHERE entries_trigram MATCH ?
                    ORDER BY rank LIMIT 140
                )
                SELECT e.id, e.word, e.compact, e.phonetic, e.pron, e.pos, e.tier, e.meanings, e.en_defs, e.examples
                FROM top_fts
                JOIN entries e ON e.id = top_fts.rowid
                WHERE e.dir = ?
                """,
                binds: [ftsExpr, direction.rawValue],
                direction: direction
            )
            for r in triRows { pool[r.id] = r }
        }

        if keys.compact.count <= 4, let firstChar = keys.compact.first {
            let shortPrefix = String(firstChar)
            let shortUpper = shortPrefix + "\u{FFFF}"
            let shortRows = queryRows(
                db: db,
                sql: "SELECT id, word, compact, phonetic, pron, pos, tier, meanings, en_defs, examples FROM entries WHERE dir = ? AND compact >= ? AND compact < ? AND length(compact) <= 6 ORDER BY tier ASC LIMIT 80",
                binds: [direction.rawValue, shortPrefix, shortUpper],
                direction: direction
            )
            for r in shortRows { pool[r.id] = r }
        }

        let ranked = Self.rankFuzzyCandidates(
            Array(pool.values),
            queryCompact: keys.compact,
            queryPhonetic: keys.phonetic
        )

        guard let best = ranked.first else {
            return DictionaryLookupResult(query: trimmed, direction: direction, primary: nil, didYouMean: false, related: [])
        }

        let isPrefix = best.compact.hasPrefix(keys.compact)
        let primaryEntry = best.toEntry(kind: isPrefix ? .prefix : .fuzzy)
        let relatedEntries = ranked.dropFirst().prefix(maxRelated).map { row in
            row.toEntry(kind: row.compact.hasPrefix(keys.compact) ? .prefix : .fuzzy)
        }

        return DictionaryLookupResult(
            query: trimmed,
            direction: direction,
            primary: primaryEntry,
            didYouMean: !isPrefix,
            related: relatedEntries
        )
    }

    private static func trigramMatchExpression(for compact: String) -> String? {
        let chars = Array(compact)
        guard chars.count >= 3 else { return nil }
        var trigrams: [String] = []
        var seen: Set<String> = []
        let limit = min(chars.count - 2, 16)
        for i in 0..<limit {
            let tri = String(chars[i..<(i + 3)])
                .replacingOccurrences(of: "\"", with: "")
            if tri.count == 3, seen.insert(tri).inserted {
                trigrams.append("\"\(tri)\"")
            }
        }
        guard !trigrams.isEmpty else { return nil }
        return trigrams.joined(separator: " OR ")
    }

    private static func rankFuzzyCandidates(
        _ candidates: [RawRow],
        queryCompact: String,
        queryPhonetic: String
    ) -> [RawRow] {
        let qLen = queryCompact.count
        let maxAllowedDist = max(2, min(5, (qLen + 1) / 2))

        var scored: [(row: RawRow, score: Double)] = []
        scored.reserveCapacity(candidates.count)

        for row in candidates {
            let isPrefix = row.compact.hasPrefix(queryCompact)
            let isPhoneticExact = !queryPhonetic.isEmpty && row.phonetic == queryPhonetic
            let dist = DictionaryNormalizer.editDistance(queryCompact, row.compact)
            let phonDist = (!queryPhonetic.isEmpty && !row.phonetic.isEmpty)
                ? DictionaryNormalizer.editDistance(queryPhonetic, row.phonetic)
                : dist

            if !isPrefix && !isPhoneticExact && dist > maxAllowedDist && phonDist > 2 {
                continue
            }

            var score = Double(dist) * 10.0
            score += Double(phonDist) * 3.5
            score += Double(abs(row.compact.count - qLen)) * 1.4
            score += Double(row.tier - 1) * 3.2

            if isPhoneticExact {
                score -= 11.0
            }
            if isPrefix {
                // Strong boost for natural prefix completion while live-typing
                let extraChars = max(0, row.compact.count - qLen)
                score = min(score, 4.0 + Double(extraChars) * 1.3 + Double(row.tier - 1) * 3.5)
            } else if let qFirst = queryCompact.first, row.compact.first == qFirst {
                score -= 2.2
            }

            scored.append((row, score))
        }

        scored.sort {
            if abs($0.score - $1.score) > 0.01 { return $0.score < $1.score }
            if $0.row.tier != $1.row.tier { return $0.row.tier < $1.row.tier }
            return $0.row.word.count < $1.row.word.count
        }
        return scored.map(\.row)
    }

    private func queryRows(
        db: OpaquePointer,
        sql: String,
        binds: [String],
        direction: DictionaryDirection
    ) -> [RawRow] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return []
        }
        defer { sqlite3_finalize(stmt) }

        for (idx, value) in binds.enumerated() {
            sqlite3_bind_text(stmt, Int32(idx + 1), value, -1, sqliteTransient)
        }

        var rows: [RawRow] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = Int(sqlite3_column_int64(stmt, 0))
            let word = Self.colString(stmt, 1)
            let compact = Self.colString(stmt, 2)
            let phonetic = Self.colString(stmt, 3)
            let pron = Self.colString(stmt, 4)
            let pos = Self.colString(stmt, 5)
            let tier = Int(sqlite3_column_int(stmt, 6))
            let meaningsRaw = Self.colString(stmt, 7)
            let meanings = meaningsRaw
                .split(separator: "\n")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let enDefsRaw = Self.colString(stmt, 8)
            let englishDefinitions: [EnglishDefinition] = enDefsRaw
                .split(separator: "\n")
                .compactMap { line in
                    let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
                    if parts.count == 2 {
                        let p = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
                        let t = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
                        return t.isEmpty ? nil : EnglishDefinition(pos: p, text: t)
                    } else {
                        let t = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
                        return t.isEmpty ? nil : EnglishDefinition(pos: "", text: t)
                    }
                }
            let examplesRaw = Self.colString(stmt, 9)
            let examples: [DictionaryExample] = examplesRaw
                .split(separator: "\n")
                .compactMap { line in
                    let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
                    let primary = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !primary.isEmpty else { return nil }
                    let secondary = parts.count == 2
                        ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
                        : ""
                    return DictionaryExample(text: primary, translation: secondary)
                }
            guard !word.isEmpty, (!meanings.isEmpty || !englishDefinitions.isEmpty) else { continue }
            rows.append(RawRow(
                id: id,
                dir: direction,
                word: word,
                compact: compact,
                phonetic: phonetic,
                pron: pron,
                pos: pos,
                tier: tier,
                meanings: meanings,
                englishDefinitions: englishDefinitions,
                examples: examples
            ))
        }
        return rows
    }

    private static func colString(_ stmt: OpaquePointer, _ index: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cStr)
    }
}


