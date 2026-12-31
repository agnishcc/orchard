import Foundation
import WebKit

/// Turns SVG files into PNGs, since iOS has no public API that reads an SVG at run time.
@MainActor
enum SVGRenderer {
    private static let maxBytes = 5_000_000

    static func isSVG(_ data: Data) -> Bool {
        source(from: data) != nil
    }

    /// Draws the SVG with its longest side at `side` pixels, or returns nil if it can't be drawn.
    static func png(from data: Data, side: Int = 768) async -> Data? {
        guard data.count <= maxBytes, let source = source(from: data) else { return nil }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
        let dataURL: String? = await withCheckedContinuation { continuation in
            webView.callAsyncJavaScript(
                script,
                arguments: ["source": source, "side": side],
                in: nil,
                in: .defaultClient
            ) { result in
                continuation.resume(returning: (try? result.get()) as? String)
            }
        }
        // The web view has to outlive the script.
        return withExtendedLifetime(webView) {
            let prefix = "data:image/png;base64,"
            guard let dataURL, dataURL.hasPrefix(prefix) else { return nil }
            return Data(base64Encoded: String(dataURL.dropFirst(prefix.count)))
        }
    }

    private static func source(from data: Data) -> String? {
        guard let text = String(data: data, encoding: .utf8),
              text.range(of: "<svg[\\s>]", options: .regularExpression) != nil else {
            return nil
        }
        return text
    }

    /// The SVG is only ever parsed as inert XML or drawn as an `<img>`, where browsers don't
    /// run its scripts or load anything it links to.
    private static let script = """
        const namespace = "http://www.w3.org/2000/svg";
        let text = source.trim();
        if (!text.includes(namespace)) {
            text = text.replace(/<svg(?=[\\s>])/, `<svg xmlns="${namespace}"`);
        }
        const root = new DOMParser().parseFromString(text, "image/svg+xml").documentElement;
        if (root.namespaceURI !== namespace || root.localName !== "svg"
            || root.getElementsByTagName("parsererror").length > 0) { return null; }

        const box = (root.getAttribute("viewBox") || "").trim().split(/[\\s,]+/).map(Number);
        const length = (name) => {
            const value = root.getAttribute(name) || "";
            return value.includes("%") ? NaN : parseFloat(value);
        };
        let width = box[2], height = box[3];
        if (!(width > 0 && height > 0)) {
            width = length("width");
            height = length("height");
            if (!(width > 0 && height > 0)) { width = height = 100; }
            root.setAttribute("viewBox", `0 0 ${width} ${height}`);
        }
        const scale = side / Math.max(width, height);
        width = Math.max(1, Math.round(width * scale));
        height = Math.max(1, Math.round(height * scale));
        root.setAttribute("width", width);
        root.setAttribute("height", height);
        root.style.width = `${width}px`;
        root.style.height = `${height}px`;

        const image = new Image();
        const loaded = new Promise((resolve, reject) => {
            image.onload = resolve;
            image.onerror = () => reject(new Error("The SVG can't be drawn"));
            setTimeout(() => reject(new Error("Timed out")), 10000);
        });
        image.src = "data:image/svg+xml;charset=utf-8,"
            + encodeURIComponent(new XMLSerializer().serializeToString(root));
        await loaded;
        const canvas = document.createElement("canvas");
        canvas.width = width;
        canvas.height = height;
        canvas.getContext("2d").drawImage(image, 0, 0, width, height);
        return canvas.toDataURL("image/png");
        """
}
