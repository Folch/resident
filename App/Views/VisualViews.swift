import HarnessKit
import SwiftUI
import WebKit

/// Renders an artifact's markup in a web view and reports how big its content
/// is, so the chat can give it exactly the room it needs.
///
/// The markup arrives already cleaned by `VisualArtifact` and is shown inside
/// `VisualPage`'s Content-Security-Policy, which runs no script but the
/// reporting one and loads nothing from anywhere. Anything that still tries to
/// leave the page dies in the navigation delegate.
struct VisualWebView: UIViewRepresentable {
    let artifact: VisualArtifact
    /// True in the full-screen viewer, where the visual is scrolled and panned.
    var interactive: Bool = false
    var onHeight: ((CGFloat) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(onHeight: onHeight) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(context.coordinator, name: "residentVisualHeight")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = interactive
        webView.scrollView.bounces = interactive
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        // A fresh nonce per page: only this page's reporting script carries it.
        webView.loadHTMLString(VisualPage.html(for: artifact, nonce: UUID().uuidString), baseURL: nil)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var onHeight: ((CGFloat) -> Void)?
        /// The page's own load from its string arrives here as the first
        /// navigation. Everything after it comes from the markup — a link
        /// tapped, a meta refresh, a script moving `location` — and is refused.
        private var pageLoaded = false

        init(onHeight: ((CGFloat) -> Void)?) { self.onHeight = onHeight }

        /// Only the first load gets through: after it, no navigation of any
        /// kind, however the markup asked for it, takes the card elsewhere.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard !pageLoaded else { decisionHandler(.cancel); return }
            pageLoaded = true
            decisionHandler(.allow)
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "residentVisualHeight", let height = message.body as? CGFloat else { return }
            DispatchQueue.main.async { self.onHeight?(height) }
        }
    }
}

/// A drawn visual in the chat: the picture, not its markup. Tall visuals get a
/// "Show more" button that opens them full screen.
struct VisualCardView: View {
    let artifact: VisualArtifact
    /// Height of the full content as measured inside the web view.
    @State private var measuredHeight: CGFloat = 0
    @State private var viewing = false

    /// How tall the inline card grows before it offers "Show more".
    private static let inlineCap: CGFloat = 420
    private static let minimumHeight: CGFloat = 140

    private var height: CGFloat {
        min(max(measuredHeight, Self.minimumHeight), Self.inlineCap)
    }

    private var isClipped: Bool { measuredHeight > Self.inlineCap }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            VisualWebView(artifact: artifact) { measured in
                measuredHeight = measured
            }
            .frame(height: height)
            .padding(.vertical, 8)
            .background(Color.white)
            if isClipped {
                Button { viewing = true } label: {
                    Label("Show more", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
        }
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
        .fullScreenCover(isPresented: $viewing) { VisualFullScreenView(artifact: artifact) }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: artifact.kind == .svg ? "chart.bar.xaxis" : "doc.richtext")
                .foregroundStyle(.tint)
            Text(artifact.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            Spacer()
            Text(artifact.kind.rawValue.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color(.tertiarySystemFill), in: Capsule())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

/// A visual on its own, filling the screen: it scrolls, and closes with Done or
/// a downward swipe.
struct VisualFullScreenView: View {
    let artifact: VisualArtifact
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VisualWebView(artifact: artifact, interactive: true) { measured in
                    height = max(measured, 1)
                }
                .frame(height: height == 0 ? nil : height)
                .padding(.vertical, 8)
            }
            .background(Color.white.ignoresSafeArea())
            .navigationTitle(artifact.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// The visual a `show_visual` call drew, or nil when the call is not one or its
/// content cannot be shown. The card stands in place of reading the markup.
enum VisualRendering {
    static func artifact(from call: ToolCall) -> VisualArtifact? {
        guard call.name == BuiltInTool.visual.rawValue else { return nil }
        return try? VisualArtifact.artifact(from: call.arguments)
    }

    /// A fenced `svg` or `html` block a model wrote in its reply is shown as the
    /// picture it draws, when it parses; anything else stays code.
    static func artifact(language: String, code: String) -> VisualArtifact? {
        switch language.lowercased() {
        case "svg": return try? VisualArtifact(kind: .svg, title: "", content: code)
        case "html": return try? VisualArtifact(kind: .html, title: "", content: code)
        default: return nil
        }
    }
}