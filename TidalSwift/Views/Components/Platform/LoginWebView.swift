//
//  LoginWebView.swift
//  TidalSwift
//

import SwiftUI
import WebKit

struct LoginWebView: View {
	let url: URL
	var shouldInterceptRedirect: ((URL) -> Bool)? = nil
	var onRedirect: ((URL) -> Void)? = nil
	var onLoadingChange: ((Bool) -> Void)? = nil
	
	var body: some View {
		PlatformLoginWebView(
			url: url,
			shouldInterceptRedirect: shouldInterceptRedirect,
			onRedirect: onRedirect,
			onLoadingChange: onLoadingChange
		)
	}
}

#if canImport(AppKit)
private struct PlatformLoginWebView: NSViewRepresentable {
	let url: URL
	var shouldInterceptRedirect: ((URL) -> Bool)?
	var onRedirect: ((URL) -> Void)?
	var onLoadingChange: ((Bool) -> Void)?
	
	func makeCoordinator() -> Coordinator {
		Coordinator(
			shouldInterceptRedirect: shouldInterceptRedirect,
			onRedirect: onRedirect,
			onLoadingChange: onLoadingChange
		)
	}
	
	func makeNSView(context: Context) -> WKWebView {
		let webView = makeWebView(coordinator: context.coordinator)
		context.coordinator.loadIfNeeded(url, in: webView)
		return webView
	}
	
	func updateNSView(_ webView: WKWebView, context: Context) {
		context.coordinator.shouldInterceptRedirect = shouldInterceptRedirect
		context.coordinator.onRedirect = onRedirect
		context.coordinator.onLoadingChange = onLoadingChange
		context.coordinator.loadIfNeeded(url, in: webView)
	}
}
#elseif canImport(UIKit)
private struct PlatformLoginWebView: UIViewRepresentable {
	let url: URL
	var shouldInterceptRedirect: ((URL) -> Bool)?
	var onRedirect: ((URL) -> Void)?
	var onLoadingChange: ((Bool) -> Void)?
	
	func makeCoordinator() -> Coordinator {
		Coordinator(
			shouldInterceptRedirect: shouldInterceptRedirect,
			onRedirect: onRedirect,
			onLoadingChange: onLoadingChange
		)
	}
	
	func makeUIView(context: Context) -> WKWebView {
		let webView = makeWebView(coordinator: context.coordinator)
		context.coordinator.loadIfNeeded(url, in: webView)
		return webView
	}
	
	func updateUIView(_ webView: WKWebView, context: Context) {
		context.coordinator.shouldInterceptRedirect = shouldInterceptRedirect
		context.coordinator.onRedirect = onRedirect
		context.coordinator.onLoadingChange = onLoadingChange
		context.coordinator.loadIfNeeded(url, in: webView)
	}
}
#endif

@MainActor
private func makeWebView(coordinator: Coordinator) -> WKWebView {
	let configuration = WKWebViewConfiguration()
	configuration.websiteDataStore = .default()
	let webView = WKWebView(frame: .zero, configuration: configuration)
	webView.navigationDelegate = coordinator
	webView.uiDelegate = coordinator
	return webView
}

@MainActor
private final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
	var shouldInterceptRedirect: ((URL) -> Bool)?
	var onRedirect: ((URL) -> Void)?
	var onLoadingChange: ((Bool) -> Void)?
	private var lastLoadedURL: URL?
	private var didInterceptRedirect = false
	
	init(
		shouldInterceptRedirect: ((URL) -> Bool)?,
		onRedirect: ((URL) -> Void)?,
		onLoadingChange: ((Bool) -> Void)?
	) {
		self.shouldInterceptRedirect = shouldInterceptRedirect
		self.onRedirect = onRedirect
		self.onLoadingChange = onLoadingChange
	}
	
	func loadIfNeeded(_ url: URL, in webView: WKWebView) {
		guard lastLoadedURL != url else { return }
		lastLoadedURL = url
		didInterceptRedirect = false
		webView.load(URLRequest(url: url))
	}
	
	private func interceptIfNeeded(_ url: URL?) -> Bool {
		guard let url, shouldInterceptRedirect?(url) == true else {
			return false
		}
		if !didInterceptRedirect {
			didInterceptRedirect = true
			onLoadingChange?(false)
			onRedirect?(url)
		}
		return true
	}
	
	func webView(
		_ webView: WKWebView,
		decidePolicyFor navigationAction: WKNavigationAction,
		decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
	) {
		if interceptIfNeeded(navigationAction.request.url) {
			decisionHandler(.cancel)
			return
		}
		decisionHandler(.allow)
	}
	
	func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
		if interceptIfNeeded(webView.url) {
			webView.stopLoading()
		}
	}
	
	func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
		onLoadingChange?(true)
	}
	
	func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
		onLoadingChange?(false)
	}
	
	func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
		onLoadingChange?(false)
	}
	
	func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
		let failingURL = (error as NSError).userInfo[NSURLErrorFailingURLErrorKey] as? URL
		if interceptIfNeeded(failingURL) {
			return
		}
		onLoadingChange?(false)
	}
	
	func webView(
		_ webView: WKWebView,
		createWebViewWith configuration: WKWebViewConfiguration,
		for navigationAction: WKNavigationAction,
		windowFeatures: WKWindowFeatures
	) -> WKWebView? {
		if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
			webView.load(URLRequest(url: url))
		}
		return nil
	}
}
