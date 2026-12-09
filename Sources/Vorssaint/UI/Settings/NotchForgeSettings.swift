// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The Git page's options, under its row in the Dynamic Island settings:
/// the accounts it follows, its cards and what earns a notice.
struct NotchForgeSettingsControls: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var forge = ForgeService.shared
    @AppStorage(DefaultsKey.notchForgeCardOrder) private var cardOrder = ""
    @AppStorage(DefaultsKey.notchForgeHiddenCards) private var hiddenCards = ""
    @AppStorage(DefaultsKey.notchForgeRefreshMinutes) private var refreshMinutes = NotchForgeSupport.defaultRefreshMinutes
    @AppStorage(DefaultsKey.notchForgeAlertReviews) private var alertReviews = true
    @AppStorage(DefaultsKey.notchForgeAlertChecks) private var alertChecks = true
    @AppStorage(DefaultsKey.notchForgeAlertPullRequests) private var alertPullRequests = true
    @AppStorage(DefaultsKey.notchForgeAlertNotifications) private var alertNotifications = false
    @State private var dragging: NotchForgeCard?
    @State private var addingAccount = false
    @State private var removing: ForgeAccount?

    private var text: ForgeStrings { FeatureStrings.forge(l10n.language) }
    private var locale: Locale { l10n.language.formattingLocale() }
    private var orderedCards: [NotchForgeCard] { NotchForgeSupport.orderedCards(stored: cardOrder) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(text.settingsDescription)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text(text.accountsTitle).font(.subheadline.weight(.medium))
            if forge.accounts.isEmpty {
                Text(text.noAccounts).font(.callout).foregroundStyle(.secondary)
            }
            ForEach(forge.accounts) { account in
                ForgeAccountRow(account: account, state: forge.states[account.id], text: text,
                                signIn: { addingAccount = true }, remove: { removing = account })
            }
            Button(text.addAccount) { addingAccount = true }

            Divider()
            Text(text.cardsTitle).font(.subheadline.weight(.medium))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                ForEach(orderedCards) { card in
                    PanelReorderableItem(item: card,
                                         order: Binding(get: { orderedCards },
                                                        set: { cardOrder = $0.map(\.rawValue).joined(separator: ",") }),
                                         dragging: $dragging) {
                        NotchEditorItem(symbol: card.symbol, title: text.card(card), included: cardBinding(card)) {
                            cardBinding(card).wrappedValue.toggle()
                        }
                        .accessibilityAction(named: FeatureStrings.clipboard(l10n.language).moveUp) { moveCard(card, by: -1) }
                        .accessibilityAction(named: FeatureStrings.clipboard(l10n.language).moveDown) { moveCard(card, by: 1) }
                    }
                }
            }
            Text(text.cardsHint).font(.caption).foregroundStyle(.secondary)
            SettingsMenuRow(symbol: "arrow.triangle.2.circlepath", title: text.refreshEvery, selection: $refreshMinutes) {
                ForEach(NotchForgeSupport.refreshMinutes, id: \.self) { minutes in
                    Text(AgentFormat.duration(minutes * 60, locale: locale, units: 1, style: .short)).tag(minutes)
                }
            }

            Divider()
            Text(text.alertsTitle).font(.subheadline.weight(.medium))
            switchRow("eye", text.alertReviews, isOn: $alertReviews)
            switchRow("checkmark.seal", text.alertChecks, isOn: $alertChecks)
            switchRow("arrow.triangle.merge", text.alertPullRequests, isOn: $alertPullRequests)
            switchRow("bell.badge", text.alertNotifications, isOn: $alertNotifications)

            Divider()
            DisclosureGroup(text.advanced) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(ForgeProvider.allCases) { ForgeClientIDField(provider: $0, text: text) }
                }
                .padding(.top, 6)
            }
            Text(text.privacyNote).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.switch)
        .sheet(isPresented: $addingAccount) { ForgeSignInSheet() }
        .alert(removing.map { text.removeTitle($0.name ?? $0.login) } ?? "", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button(text.remove, role: .destructive) {
                if let removing { forge.remove(removing) }
                removing = nil
            }
            Button(text.cancel, role: .cancel) { removing = nil }
        } message: {
            Text(text.removeDetail(removing?.provider.displayName ?? ""))
        }
        // Cards set the page's height, which the island follows.
        .onChange(of: [cardOrder, hiddenCards]) { _, _ in NotchService.shared.syncWithPreferences() }
        .onChange(of: refreshMinutes) { _, _ in forge.refresh() }
    }

    private func switchRow(_ symbol: String, _ title: String, isOn: Binding<Bool>) -> some View {
        SettingsRow(symbol: symbol, title: title) {
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch)
        }
    }

    private func cardBinding(_ card: NotchForgeCard) -> Binding<Bool> {
        Binding {
            !NotchForgeSupport.hiddenCards(stored: hiddenCards).contains(card)
        } set: { shown in
            var hidden = Set(hiddenCards.split(separator: ",").map(String.init))
            if shown { hidden.remove(card.rawValue) } else { hidden.insert(card.rawValue) }
            hiddenCards = hidden.sorted().joined(separator: ",")
        }
    }

    /// VoiceOver's way to reorder the cards, which otherwise only drag.
    private func moveCard(_ card: NotchForgeCard, by offset: Int) {
        var order = orderedCards
        guard let index = order.firstIndex(of: card), order.indices.contains(index + offset) else { return }
        order.swapAt(index, index + offset)
        cardOrder = order.map(\.rawValue).joined(separator: ",")
    }
}

extension NotchForgeCard: PanelOrderItem {}

/// One account: who it is, how it signed in, and whether it reads.
private struct ForgeAccountRow: View {
    let account: ForgeAccount
    let state: ForgeService.AccountState?
    let text: ForgeStrings
    let signIn: () -> Void
    let remove: () -> Void
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        HStack(spacing: 12) {
            ForgeAvatar(url: account.avatarURL, size: 26)
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(statusColor).frame(width: 8, height: 8)
                        .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                        .offset(x: 2, y: 2)
                }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(account.name ?? account.login)
                    if account.name != nil { Text("@" + account.login).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                Group {
                    if let failure = state?.failure {
                        Text(ForgeFailureText.message(failure, account: account, text: text)).foregroundStyle(.orange)
                    } else {
                        Text(caption).foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if state?.refreshing == true { ProgressView().controlSize(.small) }
            if state?.failure?.needsSignIn == true { Button(text.signIn, action: signIn) }
            Menu {
                Button(text.refresh) { ForgeService.shared.refresh(accountID: account.id) }
                Button(text.openOn(account.host)) { NSWorkspace.shared.open(account.profileURL) }
                Divider()
                Button(text.remove, role: .destructive, action: remove)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(account.login)
        }
    }

    private var statusColor: Color {
        if state?.failure?.needsSignIn == true { return .orange }
        if state?.failure != nil { return .yellow }
        return state?.data != nil ? .green : .gray
    }

    private var caption: String {
        let method: String
        switch account.method {
        case .browser: method = text.viaBrowser
        case .cli: method = text.viaCLI(account.provider.cli?.displayName ?? account.provider.displayName)
        case .token: method = text.viaToken
        }
        var parts = [account.usesDefaultHost ? account.provider.displayName : account.host, method]
        if let data = state?.data {
            parts.append(text.updated(data.fetched.formatted(.relative(presentation: .named)
                .locale(l10n.language.formattingLocale()))))
            if let limit = data.rateLimit, limit.remaining < limit.limit / 5 {
                parts.append(text.rateLimit(String(limit.remaining), String(limit.limit)))
            }
        }
        return parts.joined(separator: " · ")
    }
}

/// The OAuth app browser sign-in uses for one provider.
private struct ForgeClientIDField: View {
    let provider: ForgeProvider
    let text: ForgeStrings
    @AppStorage private var clientID: String

    init(provider: ForgeProvider, text: ForgeStrings) {
        self.provider = provider
        self.text = text
        _clientID = AppStorage(wrappedValue: "", DefaultsKey.notchForgeClientID(provider))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text.clientID(provider.displayName)).font(.callout)
            TextField(provider.builtInClientID ?? "Iv1.0123456789abcdef", text: $clientID)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .autocorrectionDisabled()
            HStack(spacing: 8) {
                Text(text.clientIDHint).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(text.registerApp) {
                    NSWorkspace.shared.open(provider.oauthAppRegistrationURL(host: provider.defaultHost))
                }
                .controlSize(.small)
            }
        }
    }
}

/// Adds an account: in the browser with a one-time code, with the host's
/// command-line tool's own sign-in, or with a pasted token.
struct ForgeSignInSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var forge = ForgeService.shared
    @ObservedObject private var l10n = L10n.shared
    @State private var provider: ForgeProvider = .github
    @State private var server = ""
    @State private var showsServer = false
    @State private var method = ForgeSignInSheet.initialMethod(.github)
    @State private var token = ""
    @State private var working = false
    @State private var failure: ForgeFailure?
    @State private var cli: ForgeCLIStatus = .checking
    @State private var copied = false

    private var text: ForgeStrings { FeatureStrings.forge(l10n.language) }

    /// Browser sign-in when an OAuth app is ready for it; otherwise the
    /// command-line tool, which needs nothing set up beforehand.
    static func initialMethod(_ provider: ForgeProvider) -> ForgeSignInMethod {
        if NotchForgeSupport.clientID(for: provider, host: provider.defaultHost) != nil { return .browser }
        return provider.cli != nil ? .cli : .token
    }

    /// The server typed, or the provider's own while the field is empty.
    private var host: String? {
        server.trimmingCharacters(in: .whitespaces).isEmpty ? provider.defaultHost : ForgeHost.normalized(server)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                ForgeMark(provider: provider, size: 18)
                Text(text.signInTitle).font(.title3.weight(.semibold))
            }
            if ForgeProvider.allCases.count > 1 {
                Picker(text.service, selection: $provider) {
                    ForEach(ForgeProvider.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Picker(text.signInTitle, selection: $method) {
                Label(text.methodBrowser, systemImage: ForgeSignInMethod.browser.symbol).tag(ForgeSignInMethod.browser)
                if provider.cli != nil {
                    Label(text.methodCLI, systemImage: ForgeSignInMethod.cli.symbol).tag(ForgeSignInMethod.cli)
                }
                Label(text.methodToken, systemImage: ForgeSignInMethod.token.symbol).tag(ForgeSignInMethod.token)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(working || signingIn)

            Group {
                switch method {
                case .browser: browser
                case .cli: commandLine
                case .token: personalToken
                }
            }
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .padding(14)
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            DisclosureGroup(text.server, isExpanded: $showsServer) {
                VStack(alignment: .leading, spacing: 4) {
                    TextField(provider.defaultHost, text: $server)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                    Text(host == nil ? text.failureUnreachable(server) : text.serverHint(provider.selfHostedName))
                        .font(.caption)
                        .foregroundStyle(host == nil ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
                .padding(.top, 6)
            }
            .disabled(working || signingIn)

            if let failure, !(method == .browser && signingIn) {
                Label(ForgeFailureText.message(failure, account: nil, text: text, provider: provider, host: host),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button(finished ? text.done : text.cancel) {
                    forge.cancelSignIn()
                    dismiss()
                }
                .keyboardShortcut(finished ? .defaultAction : .cancelAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onDisappear { if !finished { forge.cancelSignIn() } }
        .onChange(of: forge.signIn?.stage) { _, stage in
            switch stage {
            case .failed(let failure)?: self.failure = failure
            case .finished?: DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { dismiss() }
            default: break
            }
        }
        .onChange(of: method) { _, _ in failure = nil }
        .onChange(of: provider) { _, provider in
            failure = nil
            forge.cancelSignIn()
            method = Self.initialMethod(provider)
        }
        .task(id: "\(method.rawValue)|\(provider.rawValue)|\(host ?? "")") { await checkCLI() }
    }

    private var signingIn: Bool {
        guard let stage = forge.signIn?.stage else { return false }
        switch stage {
        case .starting, .waiting, .verifying: return true
        case .failed, .finished: return false
        }
    }

    private var finished: Bool {
        if case .finished? = forge.signIn?.stage { return true }
        return false
    }

    // MARK: Browser

    @ViewBuilder private var browser: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch forge.signIn?.stage {
            case .starting?:
                ProgressView().controlSize(.small)
            case .waiting(let authorization)?:
                Text(text.codePrompt(authorization.verification.host() ?? provider.displayName))
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Text(authorization.userCode)
                        .font(.system(size: 28, weight: .semibold, design: .monospaced))
                        .textSelection(.enabled)
                        .accessibilityLabel(authorization.userCode.map(String.init).joined(separator: " "))
                    Spacer()
                }
                Button {
                    copy(authorization.userCode)
                    NSWorkspace.shared.open(authorization.verification)
                } label: {
                    Label(text.copyAndOpen(provider.displayName), systemImage: copied ? "checkmark" : "arrow.up.forward.app")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(text.waiting).font(.caption).foregroundStyle(.secondary)
                }
            case .verifying?:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(text.verifying).foregroundStyle(.secondary)
                }
            case .finished(let account)?:
                signedIn(account.login)
            case .failed?, nil:
                HStack(spacing: 6) {
                    Text(text.browserDetail).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if let host, NotchForgeSupport.clientID(for: provider, host: host) != nil {
                        Text(text.recommended).font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                    }
                }
                // Kept in view while it is typed into, not only while it is empty.
                if provider.builtInClientID == nil || host != provider.defaultHost {
                    ForgeClientIDField(provider: provider, text: text)
                }
                Button(text.continueLabel) {
                    failure = nil
                    if let host { forge.beginBrowserSignIn(provider: provider, host: host) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(host == nil)
            }
        }
    }

    private func copy(_ code: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(code, forType: .string)
        // A one-time code is no clipboard history worth keeping.
        pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        copied = true
    }

    private func signedIn(_ login: String) -> some View {
        Label(text.signedIn("@" + login), systemImage: "checkmark.circle.fill")
            .foregroundStyle(.green)
            .font(.callout.weight(.medium))
    }

    // MARK: Command line

    @ViewBuilder private var commandLine: some View {
        if let tool = provider.cli {
            VStack(alignment: .leading, spacing: 10) {
                Text(text.cliDetail(tool.displayName)).fixedSize(horizontal: false, vertical: true)
                switch cli {
                case .checking:
                    ProgressView().controlSize(.small)
                case .missing:
                    HStack {
                        Text(text.failureCLIMissing(tool.displayName)).foregroundStyle(.secondary)
                        Spacer()
                        Button(text.install) { NSWorkspace.shared.open(tool.installURL) }
                        Button(text.checkAgain) { Task { await checkCLI() } }
                    }
                case .signedOut:
                    HStack(alignment: .top) {
                        Text(text.cliSignedOut(tool.signInCommand)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(text.checkAgain) { Task { await checkCLI() } }
                    }
                case .ready(let login):
                    HStack {
                        Label(text.signedIn("@" + login), systemImage: "person.crop.circle.badge.checkmark")
                        Spacer()
                        if working { ProgressView().controlSize(.small) }
                        Button(text.useSignIn) {
                            guard let host else { return }
                            working = true
                            failure = nil
                            Task {
                                failure = await forge.addCLI(provider: provider, host: host)
                                working = false
                                if failure == nil { dismiss() }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(working)
                    }
                }
            }
        }
    }

    private func checkCLI() async {
        guard method == .cli, let host else { return }
        cli = .checking
        cli = await forge.cliStatus(provider: provider, host: host)
    }

    // MARK: Token

    private var personalToken: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text.tokenDetail(provider.scopes.joined(separator: ", ")))
                .fixedSize(horizontal: false, vertical: true)
            SecureField(text.token, text: $token)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .onSubmit(addToken)
            HStack {
                Button(text.createToken) {
                    if let host { NSWorkspace.shared.open(provider.tokenCreationURL(host: host)) }
                }
                .disabled(host == nil)
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button(text.add, action: addToken)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(working || token.trimmingCharacters(in: .whitespaces).isEmpty || host == nil)
            }
        }
    }

    private func addToken() {
        guard let host, !working, !token.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        working = true
        failure = nil
        Task {
            failure = await forge.addToken(token, provider: provider, host: host)
            working = false
            if failure == nil {
                token = ""
                dismiss()
            }
        }
    }
}
