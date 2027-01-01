import os
import SwiftUI
import WebKit

private let accountLogger = Logger(subsystem: "dev.uswatch.us", category: "accounts")

enum AccountProvider: String, Identifiable, CaseIterable {
    case vk
    case youtube

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vk: return "vk видео"
        case .youtube: return "youtube"
        }
    }

    var subtitle: String {
        switch self {
        case .vk: return "для 18+ и закрытых роликов"
        case .youtube: return "для 18+ и ограниченных видео"
        }
    }

    var loginURL: URL {
        switch self {
        case .vk:
            return URL(string: "https://id.vk.com/")!
        case .youtube:
            return URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2F")!
        }
    }

    var homeURL: URL {
        switch self {
        case .vk:
            return URL(string: "https://vkvideo.ru/")!
        case .youtube:
            return URL(string: "https://www.youtube.com/")!
        }
    }

    var cookieDomains: [String] {
        switch self {
        case .vk: return ["vk.com", "vk.ru", "vkvideo.ru"]
        case .youtube: return ["youtube.com", "google.com"]
        }
    }

    var sessionCookieNames: Set<String> {
        switch self {
        case .vk:
            return ["remixsid", "remixnsid", "remixdsid"]
        case .youtube:
            return [
                "SID", "HSID", "SSID", "APISID", "SAPISID", "LOGIN_INFO",
                "__Secure-1PSID", "__Secure-3PSID", "__Secure-1PAPISID", "__Secure-3PAPISID"
            ]
        }
    }
}

@MainActor
enum AccountCookieHelper {
    private static func matchesDomain(_ rawDomain: String, for provider: AccountProvider) -> Bool {
        let domain = rawDomain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        return provider.cookieDomains.contains { domain == $0 || domain.hasSuffix(".\($0)") }
    }

    static func isSignedIn(_ provider: AccountProvider) async -> Bool {
        let now = Date()
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        let matched = cookies.filter { cookie in
            if let expires = cookie.expiresDate, expires <= now {
                return false
            }
            return !cookie.value.isEmpty
                && matchesDomain(cookie.domain, for: provider)
                && provider.sessionCookieNames.contains(cookie.name)
        }
        let signedIn = !matched.isEmpty
        if signedIn {
            let names = matched.map { "\($0.domain):\($0.name)" }.sorted().joined(separator: ", ")
            accountLogger.info("account status \(provider.rawValue, privacy: .public): signed in (\(names, privacy: .public))")
        } else {
            accountLogger.info("account status \(provider.rawValue, privacy: .public): signed out")
        }
        return signedIn
    }

    static func signOut(_ provider: AccountProvider) async {
        let dataStore = WKWebsiteDataStore.default()
        let cookieStore = dataStore.httpCookieStore
        let cookies = await cookieStore.allCookies()
        for cookie in cookies where matchesDomain(cookie.domain, for: provider) {
            await cookieStore.deleteCookie(cookie)
        }
        let dataTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await dataStore.dataRecords(ofTypes: dataTypes)
        let matchingRecords = records.filter { matchesDomain($0.displayName, for: provider) }
        if !matchingRecords.isEmpty {
            await dataStore.removeData(ofTypes: dataTypes, for: matchingRecords)
        }
        accountLogger.info("account sign out \(provider.rawValue, privacy: .public): removed \(matchingRecords.count) website data records")
    }
}

struct AccountLoginSheet: View {
    let provider: AccountProvider
    let initialSignedIn: Bool
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var targetURL: URL
    @State private var pageZoom: Double = 1.0
    @State private var navNonce: Int = 0
    @State private var isDetectedSignedIn: Bool
    @State private var didNotifyDone: Bool = false

    init(provider: AccountProvider, initialSignedIn: Bool = false, onDone: @escaping () -> Void) {
        self.provider = provider
        self.initialSignedIn = initialSignedIn
        self.onDone = onDone
        _targetURL = State(initialValue: initialSignedIn ? provider.homeURL : provider.loginURL)
        _isDetectedSignedIn = State(initialValue: initialSignedIn)
    }

    private func notifyDoneOnce() {
        guard !didNotifyDone else { return }
        didNotifyDone = true
        onDone()
    }

    private func refreshDetectedStatus() async {
        isDetectedSignedIn = await AccountCookieHelper.isSignedIn(provider)
    }

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text("вход: \(provider.title)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.foreground)
                        HStack(spacing: 5) {
                            Circle()
                                .fill(isDetectedSignedIn ? AppPalette.success : palette.secondary.opacity(0.45))
                                .frame(width: 6, height: 6)
                            Text(isDetectedSignedIn ? "вход выполнен" : "ожидаю вход")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(isDetectedSignedIn ? AppPalette.success : palette.secondary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(palette.surfaceMuted)
                                .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.7))
                        )
                    }
                    Text("войди в аккаунт и нажми «готово» — сессия сохранится локально")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.secondary)
                }

                Spacer()

                // Zoom controls
                HStack(spacing: 2) {
                    Button {
                        pageZoom = max(0.5, (pageZoom - 0.1).roundedToTenth)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("уменьшить масштаб")
                    .help("уменьшить масштаб")

                    Button {
                        pageZoom = 1.0
                    } label: {
                        Text("\(Int(round(pageZoom * 100)))%")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .frame(minWidth: 38, minHeight: 24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("сбросить масштаб")
                    .help("сбросить масштаб")

                    Button {
                        pageZoom = min(1.5, (pageZoom + 0.1).roundedToTenth)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("увеличить масштаб")
                    .help("увеличить масштаб")
                }
                .foregroundStyle(palette.foreground.opacity(0.85))
                .padding(.horizontal, 4)
                .background(
                    Capsule()
                        .fill(palette.surfaceMuted)
                        .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.8))
                )

                Button {
                    targetURL = provider.homeURL
                    navNonce += 1
                } label: {
                    Text("на главную")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.foreground.opacity(0.85))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(palette.surfaceMuted)
                                .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.8))
                        )
                }
                .buttonStyle(.plain)
                .help("открыть главную страницу \(provider.title)")

                Button {
                    notifyDoneOnce()
                    dismiss()
                } label: {
                    Text("готово")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(AppPalette.accentGradient))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(palette.background)

            Rectangle()
                .fill(palette.divider)
                .frame(height: 1)

            AccountLoginWebView(
                url: targetURL,
                pageZoom: pageZoom,
                navNonce: navNonce,
                onSessionMaybeChanged: {
                    Task { await refreshDetectedStatus() }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 640, idealWidth: 820, minHeight: 440, idealHeight: 580)
        .background(palette.background)
        .task {
            await refreshDetectedStatus()
        }
        .onDisappear {
            notifyDoneOnce()
        }
    }
}

private extension Double {
    var roundedToTenth: Double {
        (self * 10).rounded() / 10
    }
}

struct AccountsManagerSheet: View {
    let onAccountChanged: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var vkSignedIn: Bool = false
    @State private var youtubeSignedIn: Bool = false
    @State private var activeLoginProvider: AccountProvider?

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("аккаунты")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.foreground)
                    Text("войди один раз — 18+ и ограниченные видео откроются прямо в плеере")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.secondary)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Text("готово")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(AppPalette.accentGradient))
                }
                .buttonStyle(.plain)
            }

            accountRow(provider: .vk, isSignedIn: vkSignedIn)
            accountRow(provider: .youtube, isSignedIn: youtubeSignedIn)
        }
        .padding(18)
        .frame(width: 420)
        .background(palette.background)
        .foregroundStyle(palette.foreground)
        .sheet(item: $activeLoginProvider, onDismiss: {
            Task {
                await refresh()
                onAccountChanged()
            }
        }) { provider in
            let alreadySignedIn = provider == .vk ? vkSignedIn : youtubeSignedIn
            AccountLoginSheet(provider: provider, initialSignedIn: alreadySignedIn) {}
        }
        .onAppear {
            Task { await refresh() }
        }
    }

    private func accountRow(provider: AccountProvider, isSignedIn: Bool) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(isSignedIn ? Color(hex: 0x34C759) : palette.secondary.opacity(0.4))
                .frame(width: 7, height: 7)

            VStack(alignment: .leading, spacing: 1) {
                Text(provider.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.foreground)
                Text(isSignedIn ? "вход выполнен" : provider.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if isSignedIn {
                Button {
                    Task {
                        await AccountCookieHelper.signOut(provider)
                        await refresh()
                        onAccountChanged()
                    }
                } label: {
                    Text("выйти")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.foreground.opacity(0.85))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(palette.surfaceMuted)
                                .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.8))
                        )
                }
                .buttonStyle(.plain)
            }

            Button {
                activeLoginProvider = provider
            } label: {
                Text(isSignedIn ? "открыть" : "войти")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isSignedIn ? palette.foreground : .white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(isSignedIn ? AnyShapeStyle(palette.surfaceMuted) : AnyShapeStyle(AppPalette.accentGradient))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(isSignedIn ? palette.border : Color.clear, lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.inputBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(palette.border, lineWidth: 0.85)
                )
        )
    }

    private func refresh() async {
        vkSignedIn = await AccountCookieHelper.isSignedIn(.vk)
        youtubeSignedIn = await AccountCookieHelper.isSignedIn(.youtube)
    }
}

private struct AccountLoginWebView: NSViewRepresentable {
    let url: URL
    let pageZoom: Double
    let navNonce: Int
    let onSessionMaybeChanged: () -> Void

    @MainActor
    final class Coordinator: NSObject, WKUIDelegate, WKNavigationDelegate, WKHTTPCookieStoreObserver {
        var lastNonce: Int = -1
        var lastURL: URL?
        var onSessionMaybeChanged: (() -> Void)?
        private var debounceTask: Task<Void, Never>?

        private func scheduleSessionCheck() {
            debounceTask?.cancel()
            debounceTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                self?.onSessionMaybeChanged?()
            }
        }

        func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            scheduleSessionCheck()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            scheduleSessionCheck()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let nsError = error as NSError
            guard nsError.code != NSURLErrorCancelled else { return }
            accountLogger.error("login webview didFail: \(nsError.localizedDescription, privacy: .public)")
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let nsError = error as NSError
            guard nsError.code != NSURLErrorCancelled else { return }
            accountLogger.error("login webview provisional fail: \(nsError.localizedDescription, privacy: .public)")
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }

        func teardown() {
            debounceTask?.cancel()
            debounceTask = nil
            WKWebsiteDataStore.default().httpCookieStore.remove(self)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.uiDelegate = context.coordinator
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        webView.pageZoom = pageZoom
        context.coordinator.onSessionMaybeChanged = onSessionMaybeChanged
        context.coordinator.lastNonce = navNonce
        context.coordinator.lastURL = url
        config.websiteDataStore.httpCookieStore.add(context.coordinator)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.onSessionMaybeChanged = onSessionMaybeChanged
        if abs(webView.pageZoom - pageZoom) > 0.001 {
            webView.pageZoom = pageZoom
        }
        if context.coordinator.lastNonce != navNonce || context.coordinator.lastURL != url {
            context.coordinator.lastNonce = navNonce
            context.coordinator.lastURL = url
            webView.load(URLRequest(url: url))
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.uiDelegate = nil
        webView.navigationDelegate = nil
        coordinator.teardown()
    }
}
