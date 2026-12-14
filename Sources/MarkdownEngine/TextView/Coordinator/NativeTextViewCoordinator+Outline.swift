//
//  NativeTextViewCoordinator+Outline.swift
//  MarkdownEngine
//
//  Roci fork: the document's headings for a host's outline, the heading being read, and bringing one to the top.
//

import AppKit

/// A heading in the displayed text.
public struct MarkdownOutlineHeading: Equatable, Sendable {
    public let level: Int
    public let title: String
    /// Its line in the displayed text, UTF-16.
    public let range: NSRange
}

extension NativeTextViewCoordinator {
    /// Posts the headings when a styling pass changed them, and starts following the reading position.
    func postOutlineIfChanged(in textView: NSTextView) {
        guard let name = configuration.services.bus.outlineDidChange else { return }
        let text = textView.string
        let headings = Self.headings(in: parsedDocument(for: text).tokens, text: text as NSString)
        if headings != postedOutline {
            postedOutline = headings
            NotificationCenter.default.post(name: name, object: nil, userInfo: ["headings": headings])
        }
        watchReading(in: textView)
        postReadingHeading(in: textView)
    }

    static func headings(in tokens: [MarkdownToken], text: NSString) -> [MarkdownOutlineHeading] {
        tokens.filter { $0.kind == .heading }.map { token in
            MarkdownOutlineHeading(
                level: token.markerRanges.first?.length ?? 1,
                title: plainTitle(text.substring(with: token.contentRange)),
                range: token.range)
        }
    }

    /// A heading's words without its inline marks: links keep their text; emphasis, code and highlight marks go.
    static func plainTitle(_ markdown: String) -> String {
        markdown
            .replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\*\*|__|~~|==|[*`]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// Follows every scroll above the text view, its own and a page's it sits in, once.
    private func watchReading(in textView: NSTextView) {
        guard !watchesReading, configuration.services.bus.readingHeadingDidChange != nil else { return }
        var view = textView.superview
        while let current = view {
            if let clip = current as? NSClipView {
                watchesReading = true
                viewportObservers.append(NotificationCenter.default.addObserver(
                    forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
                ) { [weak self, weak textView] _ in
                    guard let self, let textView else { return }
                    MainActor.assumeIsolated { self.postReadingHeading(in: textView) }
                })
            }
            view = current.superview
        }
    }

    /// Posts the heading whose section holds the top of what shows, when it changed.
    func postReadingHeading(in textView: NSTextView) {
        guard let name = configuration.services.bus.readingHeadingDidChange,
              let location = topLocation(in: textView) else { return }
        let reading = postedOutline.last { $0.range.location <= location }?.range.location ?? -1
        guard reading != postedReadingLocation else { return }
        postedReadingLocation = reading
        NotificationCenter.default.post(name: name, object: nil, userInfo: ["location": reading])
    }

    /// The text location at the top of what shows, below any bar over it.
    private func topLocation(in textView: NSTextView) -> Int? {
        guard let tlm = textView.textLayoutManager, let content = tlm.textContentManager else { return nil }
        let inset = configuration.heightBehavior == .fitsContent ? 0 : textView.enclosingScrollView?.contentInsets.top ?? 0
        let top = CGPoint(
            x: textView.textContainerOrigin.x + 1,
            y: textView.visibleRect.minY + inset - textView.textContainerOrigin.y)
        guard let fragment = tlm.textLayoutFragment(for: top) else { return top.y < 0 ? -1 : nil }
        return content.offset(from: tlm.documentRange.location, to: fragment.rangeInElement.location)
    }

    /// Posts the headings and the read heading again, for a host that started listening late.
    func handleOutlineRequest() {
        guard let textView else { return }
        postedOutline = []
        postedReadingLocation = nil
        postOutlineIfChanged(in: textView)
    }

    /// Brings the heading at `userInfo["range"]` to the top of whichever scroll holds the text.
    func handleRevealHeading(_ notification: Notification) {
        guard let textView, let range = notification.userInfo?["range"] as? NSRange,
              let tlm = textView.textLayoutManager,
              let start = tlm.textContentManager?.location(tlm.documentRange.location, offsetBy: range.location),
              let inner = textView.enclosingScrollView else { return }
        var line: CGRect?
        tlm.enumerateTextLayoutFragments(from: start, options: [.ensuresLayout]) { fragment in
            line = fragment.layoutFragmentFrame
            return false
        }
        guard let line else { return }
        let scroller = configuration.heightBehavior == .fitsContent ? outerScrollView(above: inner) : inner
        guard let scroller, let document = scroller.documentView else { return }
        let rect = document.convert(textView.convert(line, to: nil), from: nil)
        let clip = scroller.contentView
        let inset = scroller.contentInsets.top
        let y = document.isFlipped ? rect.minY - inset : rect.maxY + inset - clip.bounds.height
        (scroller as? ClampedScrollView)?.cancelPendingScrollRestore()
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
        scroller.reflectScrolledClipView(clip)
        (scroller as? ClampedScrollView)?.clampToInsets()
    }

    private func outerScrollView(above inner: NSScrollView) -> NSScrollView? {
        var view = inner.superview
        while let current = view {
            if let scroll = current as? NSScrollView { return scroll }
            view = current.superview
        }
        return nil
    }
}
