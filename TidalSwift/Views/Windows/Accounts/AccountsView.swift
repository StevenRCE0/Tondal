import SwiftUI

struct AccountsView: View {
	static let windowID = "accounts"

	@Environment(TidalSwiftAppModel.self) private var appModel
	@Environment(AccountStore.self) private var accounts

	@State private var sidebarIconCenterX: CGFloat?

	var body: some View {
		@Bindable var appModel = appModel
		NavigationSplitView(columnVisibility: .constant(.all)) {
			List(selection: $appModel.accountsSelection) {
				Section {
					SidebarRow(title: "Add Account", systemImage: "plus", iconCenterX: $sidebarIconCenterX)
						.tag(AccountsSelection.add)
				}
				Section("Accounts") {
					ForEach(accounts.accounts) { account in
						AccountRow(account: account)
							.tag(AccountsSelection.account(account.id))
					}
				}
			}
			.listStyle(.sidebar)
			.frame(width: 240)
			.navigationSplitViewColumnWidth(240)
			.toolbar(removing: .sidebarToggle)
		} detail: {
			detail
				.frame(minWidth: 440)
		}
		.navigationTitle("Accounts")
		.toolbar {
			if #available(macOS 26.0, iOS 26.0, *) {
				ToolbarSpacer(.flexible)
			} else {
				ToolbarItem {
					Spacer()
				}
			}
		}
		.onAppear {
			if appModel.accountsSelection == nil {
				appModel.accountsSelection = accounts.accounts.first.map { .account($0.id) } ?? .add
			}
		}
		#if os(macOS)
		.frame(minWidth: 680, minHeight: 460)
		#endif
	}

	@ViewBuilder
	private var detail: some View {
		switch appModel.accountsSelection {
		case .account(let id) where accounts.account(id) != nil:
			AccountDetailView(accountID: id)
				.id(id)
		case .add:
			AddAccountView()
		default:
			ContentUnavailableView("No Account Selected", systemImage: "person.crop.circle")
		}
	}
}

private struct AccountRow: View {
	let account: StreamingAccount

	var body: some View {
		HStack(spacing: Inline.spacing * 2) {
			VStack(alignment: .leading, spacing: 0) {
				Text(account.displayName)
					.lineLimit(1)
				Text(StreamingProviders.provider(for: account.provider)?.descriptor.displayName ?? account.provider.rawValue)
					.font(.caption)
					.foregroundStyle(.secondary)
			}
			Spacer(minLength: 0)
		}
	}
}

#Preview {
	let appModel = TidalSwiftAppModel(accounts: AccountStore(inMemory: [
		StreamingAccount(provider: .tidal, displayName: "Alex Morgan"),
		StreamingAccount(provider: .tidal, displayName: "Sam Lee"),
	]))
	appModel.accountsSelection = .add
	return AccountsView()
		.environment(appModel)
		.environment(appModel.accounts)
		.frame(width: 820, height: 560)
}
