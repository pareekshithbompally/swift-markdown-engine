//  Roci fork: the outline a host lists.

import Foundation
import Testing
@testable import MarkdownEngine

@Suite("Outline")
struct OutlineTests {
    @Test("headings carry their level, plain title and line in the displayed text")
    func headingsFromTheParse() {
        let text = "Intro\n\n# The **claim**\n\nBody\n\n## [What shipped](https://x.y)\n\n```\n# not a heading\n```\n"
        let tokens = DocumentParseState().tokens(for: text, edit: nil)
        let headings = NativeTextViewCoordinator.headings(in: tokens, text: text as NSString)
        #expect(headings.map(\.level) == [1, 2])
        #expect(headings.map(\.title) == ["The claim", "What shipped"])
        #expect(headings.map { (text as NSString).substring(with: $0.range) } == ["# The **claim**", "## [What shipped](https://x.y)"])
    }
}
