import Foundation
import WebKit

struct WinBootError: LocalizedError, Sendable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Architecture: String, CaseIterable, Identifiable, Sendable {
    case x64, arm64
    var id: Self { self }
    var name: String { self == .x64 ? "Intel or AMD (x64)" : "Arm (64-bit)" }
    var loader: String { self == .x64 ? "bootx64.efi" : "bootaa64.efi" }
    var page: URL {
        let suffix = self == .arm64 ? "arm64" : ""
        return URL(string: "https://www.microsoft.com/en-us/software-download/windows11\(suffix)")!
    }
}

struct WindowsRelease: Sendable {
    let url: URL
    let sha256: String
    let version: String?

    static let languages = [
        "Arabic", "Brazilian Portuguese", "Bulgarian", "Chinese Simplified",
        "Chinese Traditional", "Croatian", "Czech", "Danish", "Dutch", "English",
        "English International", "Estonian", "Finnish", "French", "French Canadian",
        "German", "Greek", "Hebrew", "Hungarian", "Italian", "Japanese", "Korean",
        "Latvian", "Lithuanian", "Norwegian", "Polish", "Portuguese", "Romanian",
        "Russian", "Serbian Latin", "Slovak", "Slovenian", "Spanish", "Spanish (Mexico)",
        "Swedish", "Thai", "Turkish", "Ukrainian"
    ]

    static func displayName(_ name: String) -> String {
        name == "English" ? "English (United States)" : name
    }

    static func isMicrosoft(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        return host == "microsoft.com" || host.hasSuffix(".microsoft.com")
    }

    init(result: [String: String]) throws {
        guard let link = result["url"], let url = URL(string: link),
              Self.isMicrosoft(url), url.pathExtension.lowercased() == "iso",
              let checksum = result["hash"], checksum.count == 64,
              checksum.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else {
            throw WinBootError("Microsoft didn’t provide a usable ISO link and SHA-256 checksum.")
        }
        self.url = url
        self.sha256 = checksum.lowercased()
        self.version = result["version"].flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// Use the current retail edition from Microsoft's own form. Edition IDs and signed
/// download URLs change, so neither is persisted. Never accept a third-party mirror.
@MainActor
final class MicrosoftCatalog: NSObject, WKNavigationDelegate {
    private var failure: Error?

    func resolve(architecture: Architecture, language: String) async throws -> WindowsRelease {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1024, height: 768), configuration: config)
        web.navigationDelegate = self
        defer {
            web.stopLoading()
            web.navigationDelegate = nil
        }
        failure = nil
        web.load(URLRequest(url: architecture.page, cachePolicy: .reloadIgnoringLocalCacheData))
        let deadline = ContinuousClock.now + .seconds(90)
        var stage = "edition"
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(350))
            if let failure { throw failure }
            guard let url = web.url, url.host == "www.microsoft.com",
                  WindowsRelease.isMicrosoft(url), web.estimatedProgress >= 0.5 else { continue }
            let result = try await web.callAsyncJavaScript(
                Self.form, arguments: ["stage": stage, "language": language],
                in: nil, contentWorld: .page
            )
            guard let values = result as? [String: String] else { continue }
            if let problem = values["error"] { throw WinBootError(problem) }
            if values["url"] != nil { return try WindowsRelease(result: values) }
            if let next = values["stage"] { stage = next }
        }
        throw WinBootError("Microsoft didn’t return a download link in time. Check your connection and try again.")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failure = error
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failure = error
    }

    // Run each form action once and let the page handle its own session and validation.
    static let form = #"""
    const get = id => document.getElementById(id);
    const text = s => s.trim().replace(/\s+/g,' ');
    if (location.protocol !== 'https:' || location.hostname !== 'www.microsoft.com')
        return {error:'The download page redirected away from Microsoft.'};
    if (document.readyState === 'loading' || !window.softwareDownload) return {};
    if (stage === 'edition') {
        const select = get('product-edition');
        const edition = Array.from(select?.options || []).find(o =>
            o.value !== 'null' && /Windows 11/i.test(o.text) && /ISO/i.test(o.text));
        if (!edition || !get('submit-product-edition'))
            return {error:'The current Windows 11 edition could not be found on Microsoft’s page.'};
        select.value = edition.value;
        get('submit-product-edition').click();
        return {stage:'language'};
    }
    const error = Array.from(document.querySelectorAll('[id="errorModalMessage"]'))
                       .find(e => e.getClientRects().length && e.offsetHeight > 0);
    if (error) return {error:'Microsoft couldn’t issue a download link for this request. Try again later or use an ISO file.'};
    if (stage === 'language') {
        const select = get('product-languages');
        if (!select || select.options.length < 2) return {};
        const match = Array.from(select.options).find(o => {
            let name = '';
            try { name = JSON.parse(o.value)?.language || ''; } catch {}
            return [name,o.text].some(s => text(s).toLowerCase() === language.toLowerCase());
        });
        if (!match) return {error:'Microsoft doesn’t currently offer this language for the selected PC.'};
        select.value = match.value;
        get('submit-sku').click();
        return {stage:'link'};
    }
    const a = document.querySelector('#download-links a[href*=".iso" i]');
    if (!a) return {};
    const row = Array.from(document.querySelectorAll('tr')).find(r =>
        r.cells.length === 2 && text(r.cells[0].textContent).replace(/ 64-bit$/i,'') === language);
    return {
        url: a.href,
        hash: row?.cells[1].textContent.trim() || '',
        version: document.body.textContent.match(/Current release:.{0,100}?Version\s+(\d{2}H\d)/i)?.[1] || ''
    };
    """#
}
