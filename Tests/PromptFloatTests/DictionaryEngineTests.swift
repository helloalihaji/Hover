import XCTest
@testable import PromptFloat

final class DictionaryEngineTests: XCTestCase {
    func testExactBidirectionalLookups() async {
        let engine = DictionaryEngine.shared

        let en = await engine.lookup("schedule")
        XCTAssertEqual(en.direction, .enToFa)
        XCTAssertFalse(en.didYouMean)
        XCTAssertEqual(en.primary?.word.lowercased(), "schedule")
        XCTAssertTrue(en.primary?.meanings.contains(where: { $0.contains("برنامه") }) == true)
        XCTAssertFalse(en.primary?.englishDefinitions.isEmpty ?? true)
        XCTAssertTrue(
            en.primary?.englishDefinitions.contains(where: { $0.text.lowercased().contains("plan") }) == true
        )
        XCTAssertEqual(en.primary?.badgeLabel, "EN → FA · EN")

        let resilient = await engine.lookup("resilient")
        XCTAssertFalse(resilient.primary?.meanings.isEmpty ?? true)
        XCTAssertTrue(
            resilient.primary?.englishDefinitions.contains(where: { $0.pos == "adj." && $0.text.lowercased().contains("recover") }) == true
        )

        let fa = await engine.lookup("نرم افزار")
        XCTAssertEqual(fa.direction, .faToEn)
        XCTAssertFalse(fa.didYouMean)
        XCTAssertTrue(fa.primary?.meanings.contains(where: { $0.lowercased().contains("software") }) == true)
    }

    func testEnglishFuzzyAndPhoneticTypos() async {
        let engine = DictionaryEngine.shared

        let cases: [(typo: String, expected: String)] = [
            ("definately", "definitely"),
            ("acomodate", "accommodate"),
            ("skedule", "schedule"),
            ("enviroment", "environment"),
            ("recieve", "receive")
        ]

        for item in cases {
            let res = await engine.lookup(item.typo)
            XCTAssertEqual(
                res.primary?.word.lowercased(),
                item.expected,
                "Expected \(item.typo) to fuzzy-match \(item.expected), got \(String(describing: res.primary?.word))"
            )
            XCTAssertTrue(res.didYouMean, "Expected didYouMean=true for \(item.typo)")
            XCTAssertFalse(res.primary?.meanings.isEmpty ?? true)
            XCTAssertFalse(
                res.primary?.englishDefinitions.isEmpty ?? true,
                "Expected EN->EN definitions for \(item.expected)"
            )
        }
    }

    func testPersianHomophonesAndTypos() async {
        let engine = DictionaryEngine.shared

        // Classic homophone swap: غورباقه -> قورباغه (frog)
        let frog = await engine.lookup("غورباقه")
        XCTAssertEqual(frog.direction, .faToEn)
        XCTAssertTrue(frog.didYouMean)
        XCTAssertTrue(
            frog.primary?.meanings.contains(where: { $0.lowercased().contains("frog") }) == true,
            "Got: \(String(describing: frog.primary))"
        )

        // ط vs ت: امپراطور -> امپراتور (emperor)
        let emp = await engine.lookup("امپراطور")
        XCTAssertTrue(
            emp.primary?.meanings.contains(where: { $0.lowercased().contains("emperor") }) == true,
            "Got: \(String(describing: emp.primary))"
        )

        // ظ vs ض: انظباط -> انضباط (discipline)
        let disc = await engine.lookup("انظباط")
        XCTAssertNotNil(disc.primary)
        XCTAssertEqual(
            DictionaryNormalizer.normalizePersian(disc.primary?.word ?? "").compact,
            "انضباط"
        )
    }

    func testMorphologicalLemmas() async {
        let engine = DictionaryEngine.shared

        let running = await engine.lookup("running")
        XCTAssertNotNil(running.primary)

        let pluralFa = await engine.lookup("قورباغه‌ها")
        XCTAssertTrue(
            pluralFa.primary?.meanings.contains(where: { $0.lowercased().contains("frog") }) == true
        )
    }

    @MainActor
    func testAppStateDictionaryModeNeverEnablesAISend() async throws {
        let suiteName = "DictionaryModeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let state = AppState(
            defaults: defaults,
            apiKeyReader: { _ in "test-key" },
            apiKeyWriter: { _, _ in }
        )

        state.input = "definately"
        XCTAssertTrue(state.canSend)

        state.selectDictionaryMode()
        XCTAssertTrue(state.isDictionaryMode)
        XCTAssertFalse(state.canSend)

        for _ in 0..<20 where state.dictionaryResult.primary == nil {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(state.dictionaryResult.primary?.word.lowercased(), "definitely")
        XCTAssertTrue(state.dictionaryResult.didYouMean)
        XCTAssertFalse(state.dictionaryResult.primary?.englishDefinitions.isEmpty ?? true)
    }

    func testExamplesAreReturnedForEnglishAndPersian() async {
        let engine = DictionaryEngine.shared

        let fascinated = await engine.lookup("fasinated")
        XCTAssertEqual(fascinated.primary?.word.lowercased(), "fascinated")
        XCTAssertFalse(fascinated.primary?.examples.isEmpty ?? true)
        XCTAssertTrue(
            fascinated.primary?.examples.contains(where: { $0.text.lowercased().contains("fascinated") }) == true
        )

        let bookFa = await engine.lookup("کتاب")
        XCTAssertFalse(bookFa.primary?.examples.isEmpty ?? true)
        XCTAssertTrue(
            bookFa.primary?.examples.contains(where: { !$0.translation.isEmpty }) == true
        )
    }

    @MainActor
    func testDictionaryBackStackAndRecentSearches() async throws {
        let suiteName = "DictionaryNavTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let state = AppState(
            defaults: defaults,
            apiKeyReader: { _ in "" },
            apiKeyWriter: { _, _ in }
        )
        state.selectDictionaryMode()
        state.input = "fasinated"

        for _ in 0..<25 where state.dictionaryResult.primary == nil {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(state.dictionaryResult.primary?.word.lowercased(), "fascinated")

        // Click a close match chip ("fascinate") -> pushes "fasinated" onto back stack
        state.lookupDictionaryWord("fascinate", pushToBackStack: true)
        XCTAssertEqual(state.dictionaryBackStack, ["fasinated"])

        for _ in 0..<25 where state.dictionaryResult.primary?.word.lowercased() != "fascinate" {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(state.dictionaryResult.primary?.word.lowercased(), "fascinate")

        // Recent items should contain both "fascinate" and "fascinated"
        let recentWords = state.recentDictionaryItems.map { $0.word.lowercased() }
        XCTAssertTrue(recentWords.contains("fascinate"))
        XCTAssertTrue(recentWords.contains("fascinated"))

        // Navigate back -> restores "fasinated" and pops back stack
        state.navigateDictionaryBack()
        XCTAssertEqual(state.input, "fasinated")
        XCTAssertTrue(state.dictionaryBackStack.isEmpty)

        // Delete one recent item and verify persistence
        if let firstID = state.recentDictionaryItems.first?.id {
            state.removeRecentDictionaryItem(firstID)
            XCTAssertFalse(state.recentDictionaryItems.contains(where: { $0.id == firstID }))
        }

        let reloaded = AppState(
            defaults: defaults,
            apiKeyReader: { _ in "" },
            apiKeyWriter: { _, _ in }
        )
        XCTAssertEqual(reloaded.recentDictionaryItems.count, state.recentDictionaryItems.count)

        state.clearRecentDictionaryItems()
        XCTAssertTrue(state.recentDictionaryItems.isEmpty)
    }
}
