import Testing
@testable import DashboardCore

@Suite struct HTMLTests {
    @Test(arguments: [
        ("<p>Fish &amp; chips</p><p>aren&#39;t <b>ha</b>rd</p>", "Fish & chips aren't hard"), ("One<br>two\n  three", "One two three"),
        ("Run <code>tool &lt;name&gt;</code>", "Run tool <name>"), ("&amp;lt; caf&eacute;&hellip; &unknown; &#0;", "&lt; café… &unknown; &#0;"),
        ("1 < 2 and 3 > 2", "1 < 2 and 3 > 2"), (#"<img alt="A > B" src=x>After"#, "After"), ("<a title=Don't>x</a> y", "x y"),
        ("<!-- a --><STYLE>p { }</STYLE>One<script>if (a < b) { run(\"</p>\") }</script>", "One"), ("<img src=x>", nil), ("", nil),
    ] as [(String, String?)])
    func theFirstWordsHaveNoTags(html: String, words: String?) { #expect(firstWords(ofHTML: html) == words) }

    @Test func atMost120CharactersStay() {
        #expect(firstWords(ofHTML: "<p>\(String(repeating: "a", count: 200))</p>") == String(repeating: "a", count: 119) + "…")
    }

    @Test(arguments: ["<a ", "<a b=\"", "<!-- ", "<script>"])
    func whatHasNoEndTakesTheRest(start: String) { #expect(firstWords(ofHTML: "One \(start) two") == "One") }

    @Test(.timeLimit(.minutes(1)), arguments: ["<a \"", "<a b=\"", "<!--", "<!---->", "<script>", "<script></script>", "<", "<li>", "</p"])
    func aMillionOddBytesAreReadOnce(part: String) { _ = pieces(of: String(repeating: part, count: 1_000_000 / part.utf8.count)) }
}
