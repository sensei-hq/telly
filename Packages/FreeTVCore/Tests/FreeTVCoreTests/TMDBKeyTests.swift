import Testing

@testable import FreeTVCore

@Suite("TMDB key resolution")
struct TMDBKeyTests {
    @Test("launch argument beats user and bundled keys")
    func launchArgWins() {
        let resolved = TMDBKeyResolver.resolve(
            launchOverride: "L", userKey: "U", bundledKey: "B")
        #expect(resolved?.key == "L")
        #expect(resolved?.source == .launchArg)
    }

    @Test("user key beats bundled key")
    func userBeatsBundled() {
        let resolved = TMDBKeyResolver.resolve(
            launchOverride: nil, userKey: "U", bundledKey: "B")
        #expect(resolved?.key == "U")
        #expect(resolved?.source == .user)
    }

    @Test("bundled key fills in when nothing else is set")
    func bundledFallback() {
        let resolved = TMDBKeyResolver.resolve(
            launchOverride: nil, userKey: nil, bundledKey: "B")
        #expect(resolved?.key == "B")
        #expect(resolved?.source == .bundled)
    }

    @Test("blank strings are skipped, not used")
    func blanksSkipped() {
        let resolved = TMDBKeyResolver.resolve(
            launchOverride: "  ", userKey: "", bundledKey: "B")
        #expect(resolved?.key == "B")
        #expect(resolved?.source == .bundled)
    }

    @Test("nil when no key exists anywhere")
    func noneWhenEmpty() {
        #expect(TMDBKeyResolver.resolve(
            launchOverride: nil, userKey: " ", bundledKey: "") == nil)
    }
}
