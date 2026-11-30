import WebKit
import XCTest

@testable import HotwireCore

/// A session whose web content process iOS killed while the app was suspended. On the next
/// foreground the dead process is found before WebKit reports it, and the session is
/// rebuilt with a new web view that visits the page again.
final class SessionRecreationTests: XCTestCase {
  private var window: UIWindow!
  private let pages = PageDelegate()

  override func setUp() {
    super.setUp()
    window = UIWindow(frame: UIScreen.main.bounds)
    window.rootViewController = UIViewController()
    window.makeKeyAndVisible()
  }

  override func tearDown() {
    window.isHidden = true
    window = nil
    super.tearDown()
  }

  func test_session_whose_web_content_process_died_unreported_is_rebuilt_on_foreground() throws {
    let session = HotwiredSession(
      handle: "recreation",
      webViewConfiguration: WKWebViewConfiguration(),
      injectedJavaScriptBeforeContentLoaded: ""
    )
    let page = try bootedPage(on: session)
    let deadWebView = session.webView

    // Kills the process from this run loop turn, so the session cannot hear of it first.
    deadWebView.perform(NSSelectorFromString("_killWebContentProcess"))
    session.inspect()

    let rebuilt = expectation(for: NSPredicate { _, _ in session.webView !== deadWebView }, evaluatedWith: nil)
    wait(for: [rebuilt], timeout: 10)
    XCTAssertTrue(session.turboSession.activeVisitable === page)
    XCTAssertTrue(page.visitableView.webView === session.webView)
  }

  /// A page cold-booted from HTML carrying Turbo, appeared and rendered.
  private func bootedPage(on session: HotwiredSession) throws -> HotwiredVisitableViewController {
    let controller = HotwiredVisitableViewController(hostViewController: nil, delegate: pages)
    controller.setInitialURL(URL(string: "https://app.test/")!)
    controller.view.frame = window.bounds
    window.rootViewController!.view.addSubview(controller.view)

    let response = VisitResponse(statusCode: 200, redirected: false, responseHTML: try turboPage())
    session.turboSession.visit(controller, options: VisitOptions(action: .advance, response: response))
    controller.viewWillAppear(false)
    controller.viewDidAppear(false)

    // The first web view in a process waits for WebKit to start; a CI runner takes over a minute.
    let loaded = expectation(for: NSPredicate { _, _ in !session.webView.isLoading && session.webView.title == "Home" }, evaluatedWith: nil)
    wait(for: [loaded], timeout: 180)
    return controller
  }

  private func turboPage() throws -> String {
    let turbo = try String(contentsOf: Self.turboURL)
    return """
      <!doctype html>
      <html><head><meta charset="utf-8"><title>Home</title>
      <script>\(turbo)</script>
      </head><body><h1>Home</h1></body></html>
      """
  }

  private static let turboURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("../../../e2e/server/turbo.js")
    .standardizedFileURL
}

private final class PageDelegate: NSObject, HotwiredVisitableViewControllerDelegate {
  func visitableDidScroll(_ scrollView: UIScrollView) {}
  func visitableWillAppear() {}
  func visitableDidAppear() {}
  func visitableWillDisappear() {}
  func visitableDidRender() {}
  func showVisitableActivityIndicator() {}
  func hideVisitableActivityIndicator() {}
}
