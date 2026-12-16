import Foundation

/// The page a visual is rendered in: the artifact's markup alone inside a bare
/// document, fenced by a Content-Security-Policy so that even markup which got
/// past the sanitizer cannot run, load or navigate. What the policy says:
///
/// - `default-src 'none'`: nothing is allowed unless named below, so remote
///   loads (`<img src="https://…">`, SVG `<image href>`, `<link>`, CSS `url()`
///   and `@import`) and every script, inline handler included, are blocked.
/// - `style-src 'unsafe-inline'`: the drawing's own styles; no stylesheet is
///   loaded from anywhere.
/// - `img-src data:`: images embedded in the markup; not remote ones, which is
///   how a drawing could otherwise send what the conversation holds out of the
///   phone with no tap.
/// - `script-src` by nonce: only the page's own reporting script, with a fresh
///   nonce per page, so `<script>` or `onclick` the markup brings never runs.
///
/// The view adds the rest: it cancels the navigations the markup could ask
/// for, so no link or meta refresh can send the card to another page either.
///
/// The markup arrives already cleaned by `VisualArtifact`; the policy is the
/// layer that makes cleaning a defence in depth rather than the only wall.
public enum VisualPage {
    /// The page for an artifact. The caller makes a fresh nonce per page
    /// (`UUID().uuidString` will do); the reporting script is the only script
    /// the policy lets carry it.
    public static func html(for artifact: VisualArtifact, nonce: String) -> String {
        let fitting: String
        switch artifact.kind {
        case .svg: fitting = "svg{display:block;max-width:100%;height:auto;}"
        case .html: fitting = "body{font-family:-apple-system,system-ui,sans-serif;}"
        }
        let policy = """
            default-src 'none'; style-src 'unsafe-inline'; img-src data:; \
            script-src 'nonce-\(nonce)'; form-action 'none'; base-uri 'none'
            """
        return """
            <!doctype html><html><head>
            <meta http-equiv="Content-Security-Policy" content="\(policy)">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <style>html{color-scheme:light only}html,body{margin:0;padding:0;background:transparent;\(fitting)}</style>
            </head><body>\(artifact.markup)
            <script nonce="\(nonce)">
            (function () {
              function report() {
                var h = Math.max(document.body ? document.body.scrollHeight : 0,
                                 document.documentElement ? document.documentElement.scrollHeight : 0);
                window.webkit.messageHandlers.residentVisualHeight.postMessage(Math.ceil(h));
              }
              window.addEventListener("load", report);
              setTimeout(report, 300);
            })();
            </script>
            </body></html>
            """
    }
}
