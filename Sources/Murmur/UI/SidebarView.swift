import SwiftUI

struct SidebarView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                BrandMark(size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Murmur")
                        .font(DS.display(21, .bold))
                        .foregroundStyle(DS.ink)
                    Text(L("本地语音输入 · v{version}", ["version": AppPaths.version]))
                        .font(DS.text(11, .medium))
                        .foregroundStyle(DS.muted)
                }
            }
            .padding(.top, 48)
            .padding(.horizontal, 20)

            VStack(spacing: 4) {
                ForEach(MainTab.allCases) { tab in
                    SidebarNavRow(tab: tab)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 34)

            Spacer(minLength: 16)

            ModelStatusCard()
                .padding(.horizontal, 14)
                .padding(.bottom, 14)

            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9, weight: .semibold))
                Text(L("声音只留在这台 Mac"))
                    .font(DS.text(11, .medium))
            }
            .foregroundStyle(DS.muted.opacity(0.9))
            .padding(.horizontal, 22)
            .padding(.bottom, 22)
        }
        .frame(width: 224, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(DS.sidebar)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(DS.line.opacity(0.7))
                .frame(width: 1)
        }
        .focusEffectDisabled()
    }
}

private struct SidebarNavRow: View {
    @EnvironmentObject var state: AppState
    let tab: MainTab
    @StateObject private var hover = ViewState(false)

    private var selected: Bool { state.selectedTab == tab }
    private var hovering: Bool { hover.value }

    var body: some View {
        Button {
            state.selectedTab = tab
        } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 18)
                Text(tab.title)
                    .font(DS.text(13.5, .semibold))
                Spacer(minLength: 4)
                if tab == .history, !state.history.isEmpty {
                    Text(state.history.count > 99 ? "99+" : "\(state.history.count)")
                        .font(DS.mono(10, .medium))
                        .foregroundStyle(selected ? DS.paperRaised.opacity(0.62) : DS.muted)
                }
            }
            .foregroundStyle(selected ? DS.paperRaised : DS.ink.opacity(0.72))
            .padding(.horizontal, 11)
            .frame(height: 38)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                selected ? DS.ink : (hovering ? Color.white.opacity(0.38) : Color.clear),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
        .animation(.easeOut(duration: 0.12), value: selected)
        .accessibilityIdentifier("nav-\(tab.rawValue)")
    }
}

private struct ModelStatusCard: View {
    @EnvironmentObject var state: AppState
    @StateObject private var hover = ViewState(false)
    private var hovering: Bool { hover.value }

    var body: some View {
        Button {
            state.selectedTab = .models
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(L("当前模型"))
                        .font(DS.text(11, .semibold))
                        .foregroundStyle(DS.muted)
                    Spacer()
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                }
                Text(state.modelDisplayName)
                    .font(DS.text(12.5, .semibold))
                    .foregroundStyle(DS.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(statusText)
                    .font(DS.text(11, .medium))
                    .foregroundStyle(DS.muted)
                    .lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                hovering ? DS.paperRaised : DS.paperRaised.opacity(0.68),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(DS.line.opacity(0.8), lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
        .accessibilityLabel(L("当前模型：{name}，{status}", ["name": state.modelDisplayName, "status": statusText]))
    }

    private var statusText: String {
        switch state.engineState {
        case .ready: return L("已就绪 · 本机运行")
        case .loading: return L("正在加载模型…")
        case .failed: return L("加载失败，点击查看")
        case .stopped: return state.activeModelInstalled ? L("尚未加载") : L("还没有下载")
        }
    }

    private var statusColor: Color {
        switch state.engineState {
        case .ready: return DS.success
        case .loading: return DS.ember
        case .failed: return DS.danger
        case .stopped: return state.activeModelInstalled ? DS.faint : DS.ember
        }
    }
}
