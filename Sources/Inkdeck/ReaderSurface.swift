import AppKit
import os
import PDFKit
import SwiftUI
import WebKit

final class SurfaceHandle {
    var capture: ((@escaping (Capture) -> Void) -> Void)?
    var clearSelection: (() -> Void)?
    var scrollScreen: ((Int, Int, UUID?, @escaping () -> Void) -> Void)?
    var readingLocation: ((@escaping (ReadingPosition) -> Void) -> Void)?
    var bookmarkCapture: ((@escaping (Capture) -> Void) -> Void)?
}

private final class PaperPDFView: PDFView {
    // PDFKit can draw tiles off the main thread.
    private let night = OSAllocatedUnfairLock(initialState: false)

    func setNight(_ enabled: Bool) { night.withLock { $0 = enabled } }

    override func draw(_ page: PDFPage, to context: CGContext) {
        guard night.withLock({ $0 }) else {
            super.draw(page, to: context)
            return
        }
        let bounds = context.boundingBoxOfClipPath
        context.saveGState()
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        super.draw(page, to: context)
        context.restoreGState()

        context.saveGState()
        context.setBlendMode(.difference)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        context.setBlendMode(.normal)
        context.setFillColor(gray: 0.39, alpha: 0.26)
        context.fill(bounds)
        context.restoreGState()
    }
}

struct PDFSurface: NSViewRepresentable {
    var url: URL
    var start: ReadingPosition
    var jump: ReaderJump?
    var highlights: [TextHighlight]
    var paperTheme: PaperTheme = .light
    var handle: SurfaceHandle
    var onPosition: (ReadingPosition) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> PDFView {
        let view = PaperPDFView()
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        let coordinator = context.coordinator
        coordinator.view = view
        coordinator.updatePaper()
        view.document = PDFDocument(url: url)
        view.autoScales = true
        coordinator.observer = NotificationCenter.default.addObserver(
            forName: .PDFViewPageChanged, object: view, queue: .main
        ) { [weak coordinator] _ in
            coordinator?.pageChanged()
        }
        handle.capture = { [weak coordinator] complete in
            if let capture = coordinator?.snapshot() { complete(capture) }
        }
        handle.clearSelection = { [weak view] in view?.clearSelection() }
        handle.readingLocation = { [weak coordinator] complete in
            if let position = coordinator?.readingLocation() { complete(position) }
        }
        handle.bookmarkCapture = { [weak coordinator] complete in
            guard let coordinator, let position = coordinator.readingLocation() else { return }
            let excerpt = coordinator.view?.document?.page(at: position.unit)?.string?
                .split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            complete(Capture(quote: excerpt, position: position))
        }
        coordinator.updateHighlights()
        coordinator.move(to: start)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.updatePaper()
        context.coordinator.updateHighlights()
        if let jump, context.coordinator.lastJump != jump.id {
            context.coordinator.lastJump = jump.id
            context.coordinator.move(to: jump.position, emphasize: jump.emphasize)
        }
    }

    static func dismantleNSView(_ view: PDFView, coordinator: Coordinator) {
        coordinator.detach()
        view.clearSelection()
        view.highlightedSelections = nil
        view.document = nil
    }

    final class Coordinator {
        var parent: PDFSurface
        weak var view: PDFView?
        var observer: NSObjectProtocol?
        var lastJump: UUID?
        private var appliedHighlights: [TextHighlight]?
        private var appliedPaperTheme: PaperTheme?
        private var moving = false
        private var movementID = UUID()

        init(_ parent: PDFSurface) { self.parent = parent }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }

        func detach() {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            view = nil
        }

        func updatePaper() {
            let theme = parent.paperTheme
            guard appliedPaperTheme != theme, let view else { return }
            appliedPaperTheme = theme
            appliedHighlights = nil
            view.backgroundColor = NSColor(DeckColor.panel)
            guard let paperView = view as? PaperPDFView else { return }
            paperView.setNight(theme == .night)
            guard let previousDocument = view.document, let document = PDFDocument(url: parent.url) else { return }

            // PDFKit caches page tiles on the document. Reopen it and restore the viewport.
            let origin = view.documentView?.enclosingScrollView?.contentView.bounds.origin
            let destination = view.currentDestination
            let selectedPosition = view.currentSelection == nil ? nil : snapshot()?.position
            let scale = view.scaleFactor
            let autoScales = view.autoScales
            let wasMoving = moving
            moving = true
            defer { moving = wasMoving }
            view.document = document
            view.autoScales = autoScales
            if !autoScales { view.scaleFactor = scale }
            view.layoutDocumentView()
            if let origin, let scroll = view.documentView?.enclosingScrollView {
                scroll.contentView.scroll(to: origin)
                scroll.reflectScrolledClipView(scroll.contentView)
            } else if let destination, let oldPage = destination.page,
                      let page = document.page(at: previousDocument.index(for: oldPage)) {
                view.go(to: PDFDestination(page: page, at: destination.point))
            }
            if let selectedPosition {
                let selection = PDFSelection(document: document)
                selection.add(selections(at: selectedPosition, in: document))
                view.setCurrentSelection(selection, animate: false)
            }
        }

        func updateHighlights() {
            guard appliedHighlights != parent.highlights, let view, let document = view.document else { return }
            appliedHighlights = parent.highlights
            view.highlightedSelections = parent.highlights.flatMap { mark in
                let (red, green, blue) = mark.color.rgb
                let night = parent.paperTheme == .night
                let color = NSColor(srgbRed: CGFloat(red) / 255,
                                    green: CGFloat(green) / 255,
                                    blue: CGFloat(blue) / 255,
                                    alpha: night ? 0.32 : 0.42)
                return selections(at: mark.position, in: document).map {
                    $0.color = color
                    return $0
                }
            }
        }

        private func selections(at position: ReadingPosition, in document: PDFDocument) -> [PDFSelection] {
            let exact = (position.pdfSpans ?? []).compactMap { span -> PDFSelection? in
                guard (0..<document.pageCount).contains(span.page), let page = document.page(at: span.page),
                      span.location >= 0, span.location < page.numberOfCharacters, span.length > 0,
                      span.length <= page.numberOfCharacters - span.location else { return nil }
                return page.selection(for: NSRange(location: span.location, length: span.length))
            }
            if !exact.isEmpty { return exact }
            if (0..<document.pageCount).contains(position.unit), let rect = position.pdfRect,
               let selection = document.page(at: position.unit)?.selection(for: rect) {
                return [selection]
            }
            return []
        }

        func move(to position: ReadingPosition, emphasize: Bool = false) {
            moving = true
            let id = UUID()
            movementID = id
            DispatchQueue.main.async { [weak self] in
                guard let self, movementID == id else { return }
                defer { moving = false }
                guard let view, let document = view.document, let page = document.page(at: position.unit) else { return }
                if let point = position.pdfViewport {
                    view.clearSelection()
                    view.go(to: PDFDestination(page: page, at: point))
                } else if let rect = position.pdfRect {
                    view.go(to: rect, on: page)
                    if emphasize, position.textLength != nil,
                       let selection = selections(at: position, in: document).first {
                        selection.color = NSColor.gray.withAlphaComponent(0.4)
                        view.setCurrentSelection(selection, animate: false)
                    } else {
                        view.clearSelection()
                    }
                } else {
                    view.clearSelection()
                    view.go(to: page)
                }
            }
        }

        func pageChanged() {
            guard !moving, let view, let document = view.document, let page = view.currentPage else { return }
            parent.onPosition(ReadingPosition(unit: document.index(for: page)))
        }

        func readingLocation() -> ReadingPosition? {
            guard !moving, let view, let document = view.document, let page = view.currentPage else {
                return parent.start
            }
            let visible = view.visibleRect
            let top = NSPoint(x: visible.minX, y: view.isFlipped ? visible.minY : visible.maxY)
            let point = view.convert(top, to: page)
            return ReadingPosition(unit: document.index(for: page), pdfViewport: point)
        }

        func snapshot() -> Capture? {
            guard let view, let document = view.document, let current = view.currentPage else { return nil }
            if let selection = view.currentSelection, let first = selection.pages.first,
               let quote = selection.string?.trimmingCharacters(in: .whitespacesAndNewlines), !quote.isEmpty {
                let rect = selection.bounds(for: first)
                let bounds = first.bounds(for: .cropBox)
                let progress = bounds.height > 0 ? min(max((bounds.maxY - rect.midY) / bounds.height, 0), 1) : 0
                let spans = selection.pages.flatMap { page in
                    (0..<selection.numberOfTextRanges(on: page)).compactMap { index -> PDFTextSpan? in
                        let range = selection.range(at: index, on: page)
                        guard range.location != NSNotFound, range.length > 0 else { return nil }
                        return PDFTextSpan(page: document.index(for: page), location: range.location, length: range.length)
                    }
                }
                return Capture(quote: quote, position: ReadingPosition(unit: document.index(for: first),
                                                                        progress: progress, textLength: quote.utf16.count,
                                                                        pdfRect: rect, pdfSpans: spans))
            }
            let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: current)
            let bounds = current.bounds(for: .cropBox)
            let y = min(max(point.y, bounds.minY), bounds.maxY)
            let rect = CGRect(x: bounds.midX, y: y, width: 1, height: 1)
            let progress = bounds.height > 0 ? (bounds.maxY - y) / bounds.height : 0
            return Capture(position: ReadingPosition(unit: document.index(for: current), progress: progress, pdfRect: rect))
        }
    }
}

@MainActor
private enum ReaderWebResources {
    static let dataStore = WKWebsiteDataStore.nonPersistent()
    static var rules: WKContentRuleList?

    static func contentRules() async -> WKContentRuleList? {
        if let rules = self.rules { return rules }
        let rules = """
        [
          {"trigger":{"url-filter":".*"},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^file://"},"action":{"type":"ignore-previous-rules"}},
          {"trigger":{"url-filter":"^data:","resource-type":["image","font"]},"action":{"type":"ignore-previous-rules"}}
        ]
        """
        let compiled = try? await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "inkdeck-local-reader-v2", encodedContentRuleList: rules
        )
        self.rules = compiled
        return compiled
    }
}

struct HTMLSurface: NSViewRepresentable {
    var root: URL
    var chapters: [Chapter]
    var start: ReadingPosition
    var jump: ReaderJump?
    var highlights: [TextHighlight]
    var textLayout: BookTextLayout = .standard
    var paperTheme: PaperTheme = .light
    var handle: SurfaceHandle
    var onPosition: (ReadingPosition) -> Void
    var onLoadFailure: () -> Void
    var onLink: (Int, String?) -> Void

    private static let world = WKContentWorld.defaultClient

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let coordinator = context.coordinator
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = ReaderWebResources.dataStore
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.userContentController.add(PositionHandler(coordinator), contentWorld: Self.world, name: "inkdeckPosition")
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.bridge, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world)
        )
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.underPageBackgroundColor = NSColor(paperTheme.pageColor)
        view.navigationDelegate = coordinator
        coordinator.view = view
        handle.capture = { [weak coordinator] complete in coordinator?.snapshot(complete) }
        handle.clearSelection = { [weak view] in
            view?.evaluateJavaScript("getSelection()?.removeAllRanges()", in: nil, in: Self.world, completionHandler: nil)
        }
        handle.scrollScreen = { [weak coordinator] direction, unit, jumpID, atEdge in
            coordinator?.scrollScreen(direction, unit: unit, jumpID: jumpID, atEdge: atEdge)
        }
        handle.readingLocation = { [weak coordinator] complete in
            coordinator?.readingLocation(complete)
        }
        handle.bookmarkCapture = { [weak coordinator] complete in
            coordinator?.captureBookmark(complete)
        }
        Task { @MainActor [weak coordinator] in
            let rules = await ReaderWebResources.contentRules()
            guard let coordinator, let view = coordinator.view else { return }
            guard let rules else {
                coordinator.failLoading()
                return
            }
            view.configuration.userContentController.add(rules)
            coordinator.configured = true
            coordinator.render()
        }
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.render()
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.detach()
        view.navigationDelegate = nil
        view.configuration.userContentController.removeScriptMessageHandler(forName: "inkdeckPosition", contentWorld: world)
        view.stopLoading()
    }

    private final class PositionHandler: NSObject, WKScriptMessageHandler {
        weak var coordinator: Coordinator?

        init(_ coordinator: Coordinator) { self.coordinator = coordinator }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let url = message.frameInfo.request.url else { return }
            coordinator?.record(message.body, from: url)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: HTMLSurface
        weak var view: WKWebView?
        var configured = false
        private var loadedUnit: Int?
        private var loadedURL: URL?
        private var lastJump: UUID?
        private var navigation: WKNavigation?
        private var ready = false
        private var failed = false
        private var pending: ReaderJump?
        private var appliedHighlights: [TextHighlight]?
        private var appliedTextLayout: BookTextLayout?
        private var appliedPaperTheme: PaperTheme?

        init(_ parent: HTMLSurface) { self.parent = parent }

        func detach() {
            ready = false
            configured = false
            view = nil
            navigation = nil
            loadedURL = nil
        }

        func render() {
            guard configured, !failed, let view else { return }
            let paperColor = NSColor(parent.paperTheme.pageColor)
            if view.underPageBackgroundColor != paperColor { view.underPageBackgroundColor = paperColor }
            if let jump = parent.jump, jump.id != lastJump {
                lastJump = jump.id
                pending = jump
            }
            let position = pending?.position ?? parent.start
            guard parent.chapters.indices.contains(position.unit) else { return }
            if loadedUnit != position.unit {
                ready = false
                loadedUnit = position.unit
                appliedHighlights = nil
                appliedTextLayout = nil
                appliedPaperTheme = nil
                if pending == nil { pending = ReaderJump(position: position) }
                guard let url = chapterURL(at: position.unit),
                      FileManager.default.isReadableFile(atPath: url.path) else {
                    failLoading()
                    return
                }
                loadedURL = url
                navigation = view.loadFileURL(url, allowingReadAccessTo: pagesRoot)
                if navigation == nil { failLoading() }
            } else if ready {
                updatePaper(in: view)
                updateTextLayout()
                updateHighlights(in: position.unit)
                if let pending {
                    self.pending = nil
                    apply(pending)
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !failed, let navigation, navigation === self.navigation else { return }
            ready = true
            render()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if let navigation, navigation === self.navigation { failLoading() }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if let navigation, navigation === self.navigation { failLoading() }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            failLoading()
        }

        func failLoading() {
            guard !failed, view != nil else { return }
            failed = true
            ready = false
            navigation = nil
            // A missing file can be detected during SwiftUI's updateNSView.
            DispatchQueue.main.async { [weak self] in
                guard let self, view != nil else { return }
                parent.onLoadFailure()
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard action.targetFrame?.isMainFrame == true, let url = action.request.url,
                  let local = Self.localURL(url), local.path.hasPrefix(pagesRoot.path + "/") else {
                decisionHandler(.cancel)
                return
            }
            guard action.navigationType == .linkActivated else {
                decisionHandler(!ready && action.navigationType == .other && local == loadedURL ? .allow : .cancel)
                return
            }
            let unit = parent.chapters.indices.first { chapterURL(at: $0) == local }
            decisionHandler(.cancel)
            if let unit { parent.onLink(unit, url.fragment) }
        }

        func record(_ value: Any, from url: URL) {
            guard ready, Self.localURL(url) == loadedURL,
                  let unit = loadedUnit, let progress = value as? Double,
                  progress.isFinite, (0...1).contains(progress) else { return }
            parent.onPosition(ReadingPosition(unit: unit, progress: (progress * 1000).rounded() / 1000))
        }

        private var pagesRoot: URL { parent.root.resolvingSymlinksInPath().standardizedFileURL }

        private func chapterURL(at unit: Int) -> URL? {
            let root = pagesRoot
            let address = root.appendingPathComponent(parent.chapters[unit].path)
            guard let local = Self.localURL(address), local.path.hasPrefix(root.path + "/") else { return nil }
            return local
        }

        private static func localURL(_ url: URL) -> URL? {
            guard url.isFileURL, let host = URLComponents(url: url, resolvingAgainstBaseURL: true)?.host,
                  host.isEmpty || host == "localhost" else { return nil }
            return URL(fileURLWithPath: url.path).resolvingSymlinksInPath().standardizedFileURL
        }

        func snapshot(_ complete: @escaping (Capture) -> Void) {
            guard ready, let view, let unit = loadedUnit else {
                complete(Capture(position: parent.start))
                return
            }
            let chapter = navigation
            view.evaluateJavaScript("window.inkdeck.capture()", in: nil, in: HTMLSurface.world) { [weak self] result in
                guard let self, ready, navigation === chapter else { return }
                let values = (try? result.get()) as? [String: Any] ?? [:]
                let position = ReadingPosition(unit: unit, progress: values["progress"] as? Double ?? parent.start.progress,
                                               textOffset: values["offset"] as? Int, textLength: values["length"] as? Int)
                complete(Capture(quote: values["quote"] as? String ?? "", position: position))
            }
        }

        func scrollScreen(_ direction: Int, unit: Int, jumpID: UUID?, atEdge: @escaping () -> Void) {
            guard ready, loadedUnit == unit, lastJump == jumpID, let view else { return }
            let navigation = navigation
            view.callAsyncJavaScript("return window.inkdeck.scrollScreen(direction);",
                                     arguments: ["direction": direction], in: nil, in: HTMLSurface.world) { [weak self] result in
                guard let self, ready, self.navigation === navigation,
                      (try? result.get()) as? Bool == true else { return }
                atEdge()
            }
        }

        func readingLocation(_ complete: @escaping (ReadingPosition) -> Void) {
            guard ready, let view, let unit = loadedUnit else {
                complete(parent.start)
                return
            }
            let chapter = navigation
            let fallback = parent.start
            view.evaluateJavaScript("window.inkdeck.readingProgress()", in: nil, in: HTMLSurface.world) { [weak self] result in
                guard let self, ready, navigation === chapter else {
                    complete(fallback)
                    return
                }
                let progress = (try? result.get()) as? Double ?? parent.start.progress
                complete(ReadingPosition(unit: unit, progress: progress))
            }
        }

        func captureBookmark(_ complete: @escaping (Capture) -> Void) {
            guard ready, let view, let unit = loadedUnit else {
                complete(Capture(position: parent.start))
                return
            }
            let chapter = navigation
            view.evaluateJavaScript("window.inkdeck.bookmark()", in: nil, in: HTMLSurface.world) { [weak self] result in
                guard let self, ready, navigation === chapter else { return }
                let values = (try? result.get()) as? [String: Any] ?? [:]
                let position = ReadingPosition(unit: unit, progress: values["progress"] as? Double ?? parent.start.progress,
                                               textOffset: values["offset"] as? Int)
                complete(Capture(quote: values["quote"] as? String ?? "", position: position))
            }
        }

        private func apply(_ jump: ReaderJump) {
            var arguments: [String: Any] = ["progress": jump.position.progress, "emphasize": jump.emphasize]
            if let offset = jump.position.textOffset { arguments["offset"] = offset }
            if let length = jump.position.textLength { arguments["length"] = length }
            if let fragment = jump.fragment { arguments["fragment"] = fragment }
            if let match = jump.match { arguments["match"] = match }
            view?.callAsyncJavaScript("window.inkdeck.restore(target);", arguments: ["target": arguments],
                                      in: nil, in: HTMLSurface.world, completionHandler: nil)
        }

        private func updateHighlights(in unit: Int) {
            guard appliedHighlights != parent.highlights else { return }
            appliedHighlights = parent.highlights
            let current = parent.highlights.filter { $0.position.unit == unit }
            let entries: [[String: Any]] = current.compactMap { mark in
                guard let offset = mark.position.textOffset else { return nil }
                return ["offset": offset, "length": mark.position.textLength ?? 1,
                        "key": mark.color.rawValue, "color": mark.color.css]
            }
            view?.callAsyncJavaScript("window.inkdeck.paint(entries);", arguments: ["entries": entries],
                                      in: nil, in: HTMLSurface.world, completionHandler: nil)
        }

        private func updateTextLayout() {
            let layout = parent.textLayout.clamped
            guard appliedTextLayout != layout else { return }
            let previous = appliedTextLayout
            appliedTextLayout = layout
            guard previous != nil || layout != .standard else { return }
            view?.callAsyncJavaScript("window.inkdeck.setTextLayout(scale, width, spacing, keepPlace);",
                                      arguments: ["scale": layout.scale, "width": layout.width,
                                                  "spacing": layout.spacing, "keepPlace": previous != nil],
                                      in: nil, in: HTMLSurface.world, completionHandler: nil)
        }

        private func updatePaper(in view: WKWebView) {
            let theme = parent.paperTheme
            guard appliedPaperTheme != theme else { return }
            appliedPaperTheme = theme
            view.callAsyncJavaScript(
                "document.documentElement.toggleAttribute('data-inkdeck-night', night);",
                arguments: ["night": theme == .night], in: nil, in: HTMLSurface.world, completionHandler: nil
            )
        }
    }

    static let bridge = """
    (() => {
      'use strict';
      const body = document.body;
      if (!body) return;
      const style = document.createElementNS('http://www.w3.org/1999/xhtml', 'style');
      style.textContent = `
        html, body {
          background: #f0f0f0 !important; color: #1c1c1c !important;
          color-scheme: light !important;
        }
        body {
          box-sizing: border-box !important; width: auto !important;
          max-width: var(--inkdeck-width, 47rem) !important; margin: 0 auto !important;
          padding: 3rem clamp(1.2rem, 6vw, 4.5rem) 5rem !important;
          font: 1.15rem/var(--inkdeck-spacing, 1.66) Georgia, serif !important;
          zoom: var(--inkdeck-scale, 1) !important;
          overflow-wrap: anywhere;
        }
        p, li { line-height: var(--inkdeck-spacing, 1.66); }
        body[data-inkdeck-spacing] :is(p, li, dd, dt, td, th, blockquote, span) {
          line-height: var(--inkdeck-spacing) !important;
        }
        pre { white-space: pre-wrap; }
        img, svg, video { max-width: 100%; height: auto; }
        a { color: #484848; text-decoration: underline; }
        ::selection { color: #161616; background: #c4c4c4; }
        ::highlight(inkdeck-jump) { background: #d7d7d7; }
        \(HighlightColor.allCases.map { "::highlight(inkdeck-\($0.rawValue)) { background: \($0.css); }" }.joined(separator: "\n"))
        html[data-inkdeck-night], html[data-inkdeck-night] body {
          background: #1a1a1a !important; color: #d6d6d6 !important; color-scheme: dark !important;
        }
        html[data-inkdeck-night] body :is(p, li, dd, dt, td, th, blockquote, span, div, pre, code, h1, h2, h3, h4, h5, h6) {
          color: #d6d6d6 !important; background-color: transparent !important;
        }
        html[data-inkdeck-night] body :is(a, a span) { color: #bfbfbf !important; }
        html[data-inkdeck-night] ::selection { color: #f0f0f0; background: #505050; }
        html[data-inkdeck-night] ::highlight(inkdeck-jump) { background: #444; color: #f0f0f0; }
        \(HighlightColor.allCases.map {
            "html[data-inkdeck-night] ::highlight(inkdeck-\($0.rawValue)) { background: color-mix(in srgb, \($0.css) 25%, #1a1a1a); color: #f0f0f0; }"
        }.joined(separator: "\n"))
        html[data-inkdeck-night] [data-inkdeck-fallback] > div { opacity: 0.28 !important; }
      `;
      (document.head || body).append(style);
      const height = () => Math.max(document.documentElement.scrollHeight - innerHeight, 0);
      const progress = () => height() === 0 ? 0 : Math.max(0, Math.min(1, scrollY / height()));
      const readingProgress = () => height() === 0 ? 1 : progress();
      const reportPosition = () => window.webkit?.messageHandlers.inkdeckPosition?.postMessage(readingProgress());
      let timer;
      addEventListener('scroll', () => {
        clearTimeout(timer);
        timer = setTimeout(reportPosition, 90);
      }, { passive: true });

      function capture() {
        const selection = getSelection();
        const quote = selection?.toString().trim() || '';
        if (!quote || !selection.rangeCount) return { progress: progress(), quote: '' };
        const from = selection.getRangeAt(0);
        const prefix = document.createRange();
        prefix.selectNodeContents(body);
        prefix.setEnd(from.startContainer, from.startOffset);
        return { progress: progress(), quote, offset: prefix.toString().length, length: from.toString().length };
      }

      function bookmark() {
        for (const fraction of [0.23, 0.35, 0.5]) {
          const caret = document.caretRangeFromPoint(innerWidth / 2, innerHeight * fraction);
          const node = caret?.startContainer;
          if (node?.nodeType !== Node.TEXT_NODE || !body.contains(node) || !node.textContent.trim()) continue;
          const prefix = document.createRange();
          prefix.selectNodeContents(body);
          prefix.setEnd(node, caret.startOffset);
          return {
            offset: prefix.toString().length,
            quote: node.textContent.slice(Math.max(0, caret.startOffset - 20), caret.startOffset + 70),
            progress: readingProgress()
          };
        }
        return { quote: '', progress: readingProgress() };
      }

      let textNodes;
      function pointAt(offset, endPoint) {
        if (!textNodes) {
          textNodes = [];
          const walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT);
          let end = 0;
          while (walker.nextNode()) {
            const node = walker.currentNode;
            if (!node.length) continue;
            end += node.length;
            textNodes.push({ node, end });
          }
        }
        let low = 0;
        let high = textNodes.length;
        while (low < high) {
          const mid = (low + high) >>> 1;
          const end = textNodes[mid].end;
          if (end < offset || (!endPoint && end === offset)) low = mid + 1;
          else high = mid;
        }
        const match = textNodes[low];
        return match ? [match.node, offset - (match.end - match.node.length)] : null;
      }

      function rangeAt(offset, length) {
        if (!Number.isSafeInteger(offset) || offset < 0) return null;
        const start = pointAt(offset, false);
        const end = pointAt(offset + Math.max(length || 1, 1), true);
        if (!start || !end) return null;
        const range = document.createRange();
        range.setStart(...start);
        range.setEnd(...end);
        return range;
      }

      const nativeHighlights = CSS.highlights && typeof Highlight === 'function';
      let entries = [];
      let jumpRange = null;
      let overlay;
      function paintFallback(marks) {
        if (!overlay) {
          overlay = document.createElementNS('http://www.w3.org/1999/xhtml', 'div');
          overlay.setAttribute('aria-hidden', 'true');
          overlay.setAttribute('data-inkdeck-fallback', '');
          Object.assign(overlay.style, {
            position: 'absolute', top: '0', left: '0',
            pointerEvents: 'none', zIndex: '2147483647'
          });
          document.documentElement.append(overlay);
        }
        overlay.replaceChildren();
        for (const { range, color } of marks) {
          for (const rect of range.getClientRects()) {
            const element = document.createElementNS('http://www.w3.org/1999/xhtml', 'div');
            Object.assign(element.style, {
              position: 'absolute', backgroundColor: color, opacity: '0.46',
              top: (rect.top + scrollY) + 'px', left: (rect.left + scrollX) + 'px',
              width: rect.width + 'px', height: rect.height + 'px'
            });
            overlay.append(element);
          }
        }
      }

      function paint(updated) {
        entries = updated;
        const marks = entries.map(entry => ({ ...entry, range: rangeAt(entry.offset, entry.length) }))
          .filter(entry => entry.range);
        if (!nativeHighlights) {
          paintFallback(jumpRange ? [...marks, { range: jumpRange, color: '#9b9b9b' }] : marks);
          return;
        }
        for (const key of Array.from(CSS.highlights.keys())) {
          if (key.startsWith('inkdeck-') && key !== 'inkdeck-jump') CSS.highlights.delete(key);
        }
        const groups = new Map();
        for (const { key, range } of marks) {
          if (!groups.has(key)) groups.set(key, new Highlight());
          groups.get(key).add(range);
        }
        for (const [key, ranges] of groups) CSS.highlights.set('inkdeck-' + key, ranges);
      }

      if (!nativeHighlights) addEventListener('resize', () => paint(entries));

      function emphasize(range) {
        jumpRange = range;
        if (!nativeHighlights) { paint(entries); return; }
        if (range) CSS.highlights.set('inkdeck-jump', new Highlight(range));
        else CSS.highlights.delete('inkdeck-jump');
      }

      function restore(target) {
        emphasize(null);
        if (height() === 0) reportPosition();
        if (target.fragment) {
          const element = document.getElementById(target.fragment) ||
                          document.getElementsByName(target.fragment)[0];
          if (element) { element.scrollIntoView(); return; }
        }
        if (Number.isInteger(target.offset) && target.offset >= 0) {
          let range = rangeAt(target.offset, target.length);
          if (target.match && range?.toString() !== target.match) {
            const text = body.textContent;
            const before = target.offset >= target.match.length
              ? text.lastIndexOf(target.match, target.offset - 1) : -1;
            const after = text.indexOf(target.match, target.offset);
            const nearest = before < 0 || (after >= 0 && after - target.offset < target.offset - before) ? after : before;
            range = nearest < 0 ? null : rangeAt(nearest, target.match.length);
          }
          const rect = range?.getBoundingClientRect();
          if (rect?.height > 0) {
            scrollTo(0, Math.max(0, scrollY + rect.top - innerHeight * 0.23));
            if (target.emphasize) emphasize(range);
            return;
          }
        }
        scrollTo(0, height() * (target.progress || 0));
      }
      function scrollScreen(direction) {
        const bottom = height();
        if (direction > 0 ? bottom - scrollY <= 1 : scrollY <= 1) return true;
        const target = Math.max(0, Math.min(bottom, scrollY + direction * innerHeight * 0.9));
        scrollTo({ top: target, behavior: 'instant' });
        return false;
      }

      function setTextLayout(scale, width, spacing, keepPlace) {
        const previous = progress();
        let anchor;
        let anchorTop;
        if (keepPlace && previous > 0 && previous < 1) {
          // Use a caret rather than an element so even a long paragraph keeps its place.
          for (const fraction of [0.2, 0.35, 0.5]) {
            const candidate = document.caretRangeFromPoint(innerWidth / 2, innerHeight * fraction);
            const rect = candidate?.getBoundingClientRect();
            if (candidate?.startContainer.nodeType === Node.TEXT_NODE && rect?.height > 0 &&
                rect.top >= 0 && rect.top < innerHeight) {
              anchor = candidate;
              anchorTop = rect.top;
              break;
            }
          }
        }
        const zoom = scale / 100;
        // Scaling the body also scales its max-width; compensate so the two controls stay independent.
        body.style.setProperty('--inkdeck-scale', zoom);
        body.style.setProperty('--inkdeck-width', (width / zoom) + 'rem');
        body.style.setProperty('--inkdeck-spacing', spacing / 100);
        body.toggleAttribute('data-inkdeck-spacing', spacing !== 166);

        if (keepPlace) {
          const rect = anchor?.getBoundingClientRect();
          const top = rect?.height > 0 ? scrollY + rect.top - anchorTop : height() * previous;
          scrollTo({ top, behavior: 'instant' });
          reportPosition();
        }
        if (!nativeHighlights) paint(entries);
      }

      window.inkdeck = { capture, bookmark, readingProgress, restore, paint, scrollScreen, setTextLayout };
    })();
    """
}
