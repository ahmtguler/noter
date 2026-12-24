@testable import MarkdownEditor
import Testing

struct LinkPolicyTests {
    @Test(arguments: [
        "https://example.com/a?b=c#d",
        "HTTP://example.com",
        "mailto:me@example.com",
        "http://localhost:3000"
    ])
    func opensAllowedSchemesUnchanged(link: String) {
        #expect(LinkPolicy.resolve(link) == link)
    }

    @Test(arguments: [
        "file:///etc/passwd",
        "FILE:///etc/passwd",
        "file://[not a parseable url",
        "javascript:alert(1)",
        "javascript:1",
        "java\nscript:alert(1)",
        "data:text/html,x",
        "tel:911",
        "x-apple.systempreferences:com.apple.preference",
        "",
        "  ",
    ])
    func blocksEverythingElse(link: String) {
        #expect(LinkPolicy.resolve(link) == nil)
    }

    /// Regression: `URL(string: "localhost:3000")?.scheme` is "localhost", so
    /// these were rejected as unknown schemes and clicking them did nothing.
    @Test(arguments: [
        ("localhost:3000", "http://localhost:3000"),
        ("localhost:3000/a?b", "http://localhost:3000/a?b"),
        ("127.0.0.1:8080", "http://127.0.0.1:8080"),
        ("example.com:8080/x", "https://example.com:8080/x"),
    ])
    func opensAHostWithAPort(link: String, expected: String) {
        #expect(LinkPolicy.resolve(link) == expected)
    }

    /// A bare address in a note is a link too, but not to a web page.
    @Test
    func turnsAnEmailAddressIntoAMailtoLink() {
        #expect(LinkPolicy.resolve("me@example.com") == "mailto:me@example.com")
        #expect(LinkPolicy.resolve("example.com/@me") == "https://example.com/@me")
    }

    @Test(arguments: [
        ("example.com", "https://example.com"),
        ("www.example.com", "https://www.example.com"),
        (" example.com/a \n", "https://example.com/a"),
        ("//example.com/a", "https://example.com/a"),
        ("localhost/a", "http://localhost/a"),
        ("example.com/login?next=http://a.com", "https://example.com/login?next=http://a.com"),
    ])
    func assumesAWebAddressWithoutAScheme(link: String, expected: String) {
        #expect(LinkPolicy.resolve(link) == expected)
    }
}
