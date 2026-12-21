import SwiftUI

struct MainRootView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
            ZStack(alignment: .topTrailing) {
                Group {
                    switch state.selectedTab {
                    case .overview: OverviewView()
                    case .models: ModelsView()
                    case .history: HistoryView()
                    case .preferences: PreferencesView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                ToastOverlay()
            }
            .background(DS.paper)
        }
        .background(DS.paper)
        .ignoresSafeArea()
        .preferredColorScheme(.light)
        .environment(\.locale, L10n.locale)
        .id(state.settings.uiLanguage)
    }
}
