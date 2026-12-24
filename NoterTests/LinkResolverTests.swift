import Foundation
@testable import Noter
import Testing

struct LinkResolverTests {
    @Test(arguments: [
        ("https://example.com/a?b=c#d", "https://example.com/a?b=c#d"),
        ("http://localhost:3000/a", "http://localhost:3000/a"),
        ("mailto:a@b.c", "mailto:a@b.c"),
        ("mailto:a@b.c?subject=hi there", "mailto:a@b.c?subject=hi%20there"),
        ("https://[::1]:8080/a", "https://[::1]:8080/a")
    ])
    func resolves(destination: String, expected: String) {
        #expect(LinkResolver.url(for: destination)?.absoluteString == expected)
    }

    @Test(arguments: [
        ("https://example.com/a%20b", "https://example.com/a%20b"),
        ("https://example.com/a%20b c", "https://example.com/a%20b%20c"),
        ("https://example.com/100%", "https://example.com/100%25"),
        ("https://example.com/straße", "https://example.com/stra%C3%9Fe"),
        ("https://münchen.de/a%20b", "https://xn--mnchen-3ya.de/a%20b"),
        ("https://en.wikipedia.org/wiki/Cat_(disambiguation)", "https://en.wikipedia.org/wiki/Cat_(disambiguation)")
    ])
    func escapesOnlyWhatNeedsEscaping(destination: String, expected: String) {
        #expect(LinkResolver.url(for: destination)?.absoluteString == expected)
    }

    @Test(arguments: ["", "https://", "https:///path"])
    func rejectsWhatCannotBeOpened(destination: String) {
        #expect(LinkResolver.url(for: destination) == nil)
    }
}
