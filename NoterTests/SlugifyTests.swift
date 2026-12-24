@testable import Noter
import Testing

struct SlugifyTests {
    @Test
    func stripsLeadingHeadingMarkers() {
        #expect(Slugify.filename(from: "# Hello World") == "Hello World")
        #expect(Slugify.filename(from: "### Subhead") == "Subhead")
    }

    @Test
    func usesFirstNonEmptyLine() {
        #expect(Slugify.filename(from: "\n\n# Title\n\nbody") == "Title")
    }

    @Test
    func emptyInputFallsBackToUntitled() {
        #expect(Slugify.filename(from: "") == "Untitled")
        #expect(Slugify.filename(from: "   \n   ") == "Untitled")
    }

    @Test
    func removesInvalidFilesystemCharacters() {
        #expect(Slugify.filename(from: "Foo/Bar:Baz?") == "FooBarBaz")
    }

    @Test
    func capsAtMaxLength() {
        let long = String(repeating: "a", count: 200)
        let slug = Slugify.filename(from: long)
        #expect(slug.count <= Slugify.maxLength)
    }

    @Test
    func collapsesWhitespace() {
        #expect(Slugify.filename(from: "Hello    world\t\tagain") == "Hello world again")
    }

    @Test
    func titleStripsHeadingMarkers() {
        #expect(Slugify.title(from: "## My Note\n\ntext") == "My Note")
    }

    @Test
    func titleEmptyForBlankBody() {
        #expect(Slugify.title(from: "").isEmpty)
    }

    // MARK: - Frontmatter

    @Test
    func titleSkipsFrontmatter() {
        let body = "---\ntags: [work]\ncreated: 2026-01-01\n---\n\n# Real title\n\ntext"
        #expect(Slugify.title(from: body) == "Real title")
        #expect(Slugify.filename(from: body) == "Real title")
    }

    @Test
    func titleSkipsFrontmatterWithWindowsLineEndings() {
        #expect(Slugify.title(from: "---\r\ntags: x\r\n---\r\n# Real\r\n") == "Real")
    }

    @Test
    func unterminatedFrontmatterIsOrdinaryText() {
        #expect(Slugify.title(from: "---\ntags: x\n\n# Heading") == "---")
    }

    @Test
    func frontmatterOnlyCountsOnTheVeryFirstLine() {
        #expect(Slugify.title(from: "Intro\n---\na: b\n---\nRest") == "Intro")
        #expect(Slugify.title(from: "\n---\na: b\n---\nRest") == "---")
    }

    @Test
    func duplicateMarksTheTitleBelowFrontmatter() {
        let body = "---\ntags: x\n---\n# Plan\n\ntext\n"
        #expect(Slugify.bodyMarkedAsDuplicate(body) == "---\ntags: x\n---\n# Plan (copy)\n\ntext\n")
    }

    @Test
    func duplicateOfFrontmatterAloneKeepsTheBlockIntact() {
        #expect(Slugify.bodyMarkedAsDuplicate("---\ntags: x\n---") == "---\ntags: x\n---\n(copy)")
    }

    @Test
    func duplicateKeepsNumberingAndBlankBodies() {
        #expect(Slugify.bodyMarkedAsDuplicate("\n# A (copy)\nb") == "\n# A (copy 2)\nb")
        #expect(Slugify.bodyMarkedAsDuplicate("# A (copy 2)") == "# A (copy 3)")
        #expect(Slugify.bodyMarkedAsDuplicate("  \n ") == "(copy)")
    }

    // MARK: - Names the file system accepts

    @Test(arguments: [
        (".env notes", "env notes"),
        ("# ...and more", "and more"),
        (". . spaced", "spaced"),
        ("/.hidden", "hidden"),
        ("...", "Untitled"),
    ])
    func leadingDotsCannotHideTheFile(body: String, expected: String) {
        #expect(Slugify.filename(from: body) == expected)
    }

    /// APFS refuses these, and the note could then never be saved.
    @Test(arguments: [0x0378, 0xFFFF, 0xFDD0] as [UInt32])
    func unassignedCodePointsAreDropped(codePoint: UInt32) throws {
        let scalar = try #require(Unicode.Scalar(codePoint))
        #expect(Slugify.filename(from: "a\(scalar)b 🫩") == "ab 🫩")
    }

    @Test
    func capsByBytesWithoutSplittingAGrapheme() {
        let family = "👨‍👩‍👧‍👦"
        let slug = Slugify.filename(from: String(repeating: family, count: 80))
        #expect((slug + " 99.md").utf8.count <= 255)
        #expect(!slug.isEmpty)
        #expect(slug.allSatisfy { String($0) == family })
    }
}
