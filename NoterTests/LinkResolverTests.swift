import Foundation
@testable import Noter
import Testing

struct LinkResolverTests {
    @Test(arguments: [
        // Already complete.
        ("https://example.com/a?b=c#d", "https://example.com/a?b=c#d"),
        ("obsidian://open?vault=a&file=b c", "obsidian://open?vault=a&file=b%20c"),
        ("mailto:a@b.c", "mailto:a@b.c"),
        ("mailto:a@b.c?subject=hi there", "mailto:a@b.c?subject=hi%20there"),
        ("tel:112", "tel:112"),
        // Missing a scheme.
        ("example.com", "https://example.com"),
        ("  example.com/a\n", "https://example.com/a"),
        ("//example.com/a", "https://example.com/a"),
        ("me@example.com", "mailto:me@example.com"),
        ("example.com?next=http://other.com", "https://example.com?next=http://other.com"),
        // host:port, which has the same shape as scheme:path.
        ("localhost:3000", "http://localhost:3000"),
        ("localhost:3000/a", "http://localhost:3000/a"),
        ("localhost.example.com", "https://localhost.example.com"),
        ("example.com:8080?q=1", "https://example.com:8080?q=1"),
        ("192.168.1.1:80", "https://192.168.1.1:80"),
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
        ("münchen.de/a%20b", "https://xn--mnchen-3ya.de/a%20b"),
        ("https://en.wikipedia.org/wiki/Cat_(disambiguation)", "https://en.wikipedia.org/wiki/Cat_(disambiguation)")
    ])
    func escapesOnlyWhatNeedsEscaping(destination: String, expected: String) {
        #expect(LinkResolver.url(for: destination)?.absoluteString == expected)
    }

    @Test(arguments: ["", "   ", "https://", "https:///path"])
    func rejectsWhatCannotBeOpened(destination: String) {
        #expect(LinkResolver.url(for: destination) == nil)
    }
}
