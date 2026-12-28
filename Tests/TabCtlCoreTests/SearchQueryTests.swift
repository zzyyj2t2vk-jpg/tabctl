import Testing
@testable import TabCtlCore

@Suite struct SearchQueryTests {
    @Test func emptyQueryMatchesEverything() {
        #expect(SearchQuery("").matches(appName: "Notes", title: ""))
        #expect(SearchQuery("   ").matches(appName: "Notes", title: "List"))
    }

    @Test func wordsMatchAppNameAndTitleInAnyOrder() {
        #expect(SearchQuery("git saf").matches(appName: "Safari", title: "GitHub"))
        #expect(SearchQuery("safari git").matches(appName: "Safari", title: "GitHub"))
        #expect(!SearchQuery("git mail").matches(appName: "Safari", title: "GitHub"))
    }

    @Test func caseAndAccentsAreIgnored() {
        #expect(SearchQuery("CAFE").matches(appName: "Notes", title: "Café"))
        #expect(SearchQuery("özet").matches(appName: "Pages", title: "OZET 2026"))
    }

    @Test func turkishLettersMatchTheirPlainForms() {
        #expect(SearchQuery("istanbul").matches(appName: "Maps", title: "İSTANBUL"))
        #expect(SearchQuery("sinif").matches(appName: "Pages", title: "Sınıf listesi"))
        #expect(SearchQuery("ısı").matches(appName: "Notes", title: "ISI ölçümü"))
    }
}
