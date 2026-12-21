import WebKit

struct SVGArtwork: FileArtworkSource {
  let url: URL

  func makeImage() async -> CGImage? {
    let image: UIImage? = await withSecurityScopedData { data in
      await SVG().render(data: data)
    }
    guard let image else { return nil }
    return await Artwork.raster(image)
  }
}

@MainActor final class SVG: NSObject, WKNavigationDelegate {
  private var pending: CheckedContinuation<Bool, Never>?
  private func finish(_ success: Bool) {
    pending?.resume(returning: success)
    pending = nil
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(true) }
  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    finish(false)
  }
  func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) { finish(false) }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finish(false) }

  func render(data: Data) async -> UIImage? {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.defaultWebpagePreferences.allowsContentJavaScript = false
    let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 512, height: 512), configuration: config)
    view.navigationDelegate = self
    view.isOpaque = false
    view.backgroundColor = .clear
    view.scrollView.backgroundColor = .clear
    view.underPageBackgroundColor = .clear
    let html = """
      <meta name="viewport" content="width=device-width,initial-scale=1">
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
      <body style="margin:0"><img style="width:100%;height:100%;object-fit:contain" src="data:image/svg+xml;base64,\(data.base64EncodedString())">
      """
    let timeout = Task {
      try await Task.sleep(for: .seconds(8))
      finish(false)
    }
    defer { timeout.cancel() }
    let ok = await withCheckedContinuation {
      pending = $0
      view.loadHTMLString(html, baseURL: nil)
    }
    guard ok else { return nil }
    return try? await view.takeSnapshot(configuration: nil)
  }
}
