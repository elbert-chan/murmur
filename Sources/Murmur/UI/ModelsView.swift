import SwiftUI

struct ModelsView: View {
    @EnvironmentObject var state: AppState
    @StateObject private var removalCandidate = ViewState<CatalogModel?>(nil)
    @StateObject private var showingRemoval = ViewState(false)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(
                    title: L("挑一副顺手的耳朵。"),
                    subtitle: L("模型只下载一次，之后断网也能用。声音和文字都只留在这台 Mac 上。")
                )

                CurrentEnginePanel()

                if let draft = ModelCatalog.liveDraftModel {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(L("实时草稿引擎"))
                                .font(DS.text(12, .semibold))
                                .foregroundStyle(DS.muted)
                            Text(L("边说边写时只追加它确认的词；按下停止后，由主模型补标点并校正定稿。"))
                                .font(DS.text(11.5))
                                .foregroundStyle(DS.faint)
                        }
                        .padding(.horizontal, 4)
                        ModelCard(model: draft) {
                            removalCandidate.value = draft
                            showingRemoval.value = true
                        }
                    }
                }

                Text(L("最终转写模型"))
                    .font(DS.text(12, .semibold))
                    .foregroundStyle(DS.muted)
                    .padding(.horizontal, 4)

                VStack(spacing: 12) {
                    ForEach(ModelCatalog.finalModels) { model in
                        ModelCard(model: model) {
                            removalCandidate.value = model
                            showingRemoval.value = true
                        }
                    }
                }

                storageFooter
            }
            .padding(.horizontal, 42)
            .padding(.top, 45)
            .padding(.bottom, 36)
            .pageFrame(maxWidth: 940)
        }
        .scrollIndicators(.hidden)
        .background(DS.paper)
        .confirmationDialog(
            L("删除 {name}？", ["name": removalCandidate.value?.name ?? L("这个模型")]),
            isPresented: $showingRemoval.value,
            titleVisibility: .visible,
            presenting: removalCandidate.value
        ) { model in
            Button(L("删除模型"), role: .destructive) {
                state.removeModel(model)
            }
            Button(L("取消"), role: .cancel) {}
        } message: { model in
            Text(L("只会删除本机上的模型文件（{size}），之后可以重新下载。听写历史不会受影响。", ["size": model.sizeText]))
        }
    }

    private var storageFooter: some View {
        HStack(alignment: .center, spacing: 11) {
            Image(systemName: "internaldrive")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DS.muted)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("模型保存在"))
                    .font(DS.text(11, .semibold))
                    .foregroundStyle(DS.muted)
                Text("~/Library/Application Support/Murmur/Models")
                    .font(DS.mono(10.5))
                    .foregroundStyle(DS.muted.opacity(0.9))
                    .textSelection(.enabled)
            }
            Spacer()
            if state.models.allocatedStorageBytes() > 0 {
                Text(L("已占用 {size}", ["size": ModelCatalog.formatBytes(state.models.allocatedStorageBytes())]))
                    .font(DS.text(11.5))
                    .foregroundStyle(DS.muted)
            }
            Button(L("在 Finder 中显示")) {
                state.revealModelsInFinder()
            }
            .buttonStyle(MurmurButtonStyle(kind: .secondary, compact: true))
        }
        .padding(.horizontal, 6)
        .padding(.top, 2)
    }
}

// MARK: - Current engine

private struct CurrentEnginePanel: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        HStack(spacing: 15) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                Image(systemName: "waveform")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(DS.sage)
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(L("当前模型"))
                        .font(DS.text(11, .semibold))
                        .foregroundStyle(DS.paperRaised.opacity(0.52))
                    statusPill
                }
                Text(state.modelDisplayName)
                    .font(DS.display(20, .semibold))
                    .foregroundStyle(DS.paperRaised)
                    .lineLimit(1)
                Text(detailText)
                    .font(DS.text(12))
                    .foregroundStyle(DS.paperRaised.opacity(0.58))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            trailingControl
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#101E17"), Color(hex: "#1A3025")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Circle()
                    .fill(DS.ember.opacity(0.17))
                    .frame(width: 150, height: 150)
                    .blur(radius: 50)
                    .offset(x: 160, y: 30)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        switch state.engineState {
        case .ready:
            HStack(spacing: 4) {
                Circle().fill(DS.sage).frame(width: 5, height: 5)
                Text(L("已就绪")).font(DS.text(10.5, .semibold)).foregroundStyle(DS.sage)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.white.opacity(0.08), in: Capsule())
        case .loading:
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini).scaleEffect(0.65).frame(width: 10, height: 10)
                Text(L("载入中")).font(DS.text(10.5, .semibold)).foregroundStyle(DS.sage)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.white.opacity(0.08), in: Capsule())
        case .failed:
            Text(L("加载失败")).font(DS.text(10.5, .semibold)).foregroundStyle(DS.ember)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(DS.ember.opacity(0.15), in: Capsule())
        case .stopped:
            Text(state.activeModelInstalled ? L("尚未加载") : L("未下载"))
                .font(DS.text(10.5, .semibold))
                .foregroundStyle(DS.paperRaised.opacity(0.5))
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Color.white.opacity(0.06), in: Capsule())
        }
    }

    private var detailText: String {
        switch state.engineState {
        case .ready(_, let backend, let device):
            let accelerator: String
            if let backend, backend.uppercased().hasPrefix("MTL") || device != nil {
                accelerator = "Metal"
            } else {
                accelerator = backend ?? L("本机")
            }
            return L("已在本机运行 · {accelerator} · {device}", ["accelerator": accelerator, "device": device ?? "Apple Silicon"])
        case .loading:
            return L("正在把模型载入内存，第一次可能需要几秒。")
        case .failed(let message):
            return L("加载失败：{message}", ["message": message])
        case .stopped:
            return state.activeModelInstalled
                ? L("模型已安装，下次开始听写时会自动载入。")
                : L("还没有下载模型，从下面选一个开始。")
        }
    }

    @ViewBuilder
    private var trailingControl: some View {
        switch state.engineState {
        case .loading:
            ProgressView()
                .controlSize(.small)
                .tint(DS.sage)
                .frame(width: 34, height: 34)
        case .ready:
            Button {
                state.reloadActiveModel()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(DarkIconButtonStyle())
            .help(L("重新加载模型"))
            .accessibilityLabel(L("重新加载模型"))
            .disabled(state.isDictationBusy)
        case .failed, .stopped:
            if state.activeModelInstalled {
                Button(L("重试加载")) {
                    state.reloadActiveModel()
                }
                .buttonStyle(MurmurButtonStyle(kind: .light, compact: true))
                .disabled(state.isDictationBusy)
            }
        }
    }
}

private struct DarkIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(DS.paperRaised.opacity(0.8))
            .frame(width: 32, height: 32)
            .background(Color.white.opacity(configuration.isPressed ? 0.16 : 0.09), in: Circle())
            .contentShape(Circle())
    }
}

// MARK: - Model card

private struct ModelCard: View {
    @EnvironmentObject var state: AppState
    let model: CatalogModel
    let onRequestRemove: () -> Void

    private var installed: Bool { state.models.isInstalled(model.id) }
    private var downloadState: ModelDownloadState { state.models.state(for: model.id) }
    private var isActive: Bool { state.settings.activeModelID == model.id && installed }
    private var isBusy: Bool { state.isDictationBusy }
    private var isDraft: Bool { model.isLiveDraftOnly }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                modelGlyph
                VStack(alignment: .leading, spacing: 5) {
                    titleRow
                    Text(model.summary)
                        .font(DS.text(12.5))
                        .foregroundStyle(DS.muted)
                        .lineSpacing(2.5)
                        .fixedSize(horizontal: false, vertical: true)
                    metaRow
                }
                Spacer(minLength: 12)
                actionArea
            }

            if case .downloading(let progress, let received, let total) = downloadState {
                downloadProgress(progress: progress, received: received, total: total)
            } else if case .verifying = downloadState {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).scaleEffect(0.8)
                    Text(L("下载完成，正在校验文件完整性…"))
                        .font(DS.text(12))
                        .foregroundStyle(DS.muted)
                    Spacer()
                }
                .padding(.top, 14)
            } else if case .error(let message) = downloadState {
                errorBanner(message)
            }
        }
        .padding(17)
        .panel(
            cornerRadius: 18,
            fill: isActive ? Color(hex: "#F8FBF7") : DS.panel,
            border: isActive ? DS.sageDeep.opacity(0.42) : DS.line.opacity(0.85)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("model-\(model.id)")
    }

    private var modelGlyph: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(glyphBackground)
            Image(systemName: glyphName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(glyphForeground)
        }
        .frame(width: 46, height: 46)
    }

    private var glyphName: String {
        switch model.id {
        case "qwen3-0.6b": return "text.bubble.fill"
        case "sensevoice-small": return "bolt.fill"
        case "qwen3-1.7b": return "sparkles"
        case "nemotron-3.5-streaming-0.6b": return "waveform"
        default: return "globe"
        }
    }

    private var glyphBackground: Color {
        switch model.id {
        case "qwen3-0.6b": return DS.sageSoft
        case "sensevoice-small": return DS.emberSoft
        case "qwen3-1.7b": return DS.sidebar
        case "nemotron-3.5-streaming-0.6b": return DS.sageSoft
        default: return Color(hex: "#E9E4F0")
        }
    }

    private var glyphForeground: Color {
        switch model.id {
        case "qwen3-0.6b": return DS.sageDeep
        case "sensevoice-small": return DS.emberDeep
        case "qwen3-1.7b": return DS.ink.opacity(0.78)
        case "nemotron-3.5-streaming-0.6b": return DS.sageDeep
        default: return Color(hex: "#5B4D78")
        }
    }

    private var titleRow: some View {
        HStack(spacing: 8) {
            Text(model.name)
                .font(DS.display(16.5, .semibold))
                .foregroundStyle(DS.ink)
            if let badge = model.badge {
                Pill(text: badge, kind: .accent)
            }
            if isActive {
                Pill(text: L("使用中"), kind: .dark, icon: "checkmark")
            }
            if isDraft && installed {
                Pill(text: state.settings.liveTyping ? L("实时草稿已开启") : L("已就绪"), kind: .dark, icon: "checkmark")
            }
        }
    }

    private var metaRow: some View {
        HStack(spacing: 6) {
            Text(model.tagline)
                .font(DS.text(11.5, .semibold))
                .foregroundStyle(DS.sageDeep)
            Text("·")
                .foregroundStyle(DS.faint)
            Text(L("{parameters} 参数", ["parameters": model.parameters]))
                .font(DS.text(11.5))
                .foregroundStyle(DS.muted)
            Text("·")
                .foregroundStyle(DS.faint)
            Text(model.sizeText)
                .font(DS.text(11.5))
                .foregroundStyle(DS.muted)
            if installed {
                Text("·")
                    .foregroundStyle(DS.faint)
                Label(L("已安装"), systemImage: "checkmark")
                    .font(DS.text(11.5, .medium))
                    .foregroundStyle(DS.muted)
                    .labelStyle(.titleAndIcon)
            }
        }
    }

    @ViewBuilder
    private var actionArea: some View {
        switch downloadState {
        case .downloading, .verifying:
            EmptyView()
        case .error:
            Button(L("重试")) {
                state.retryDownload(model)
            }
            .buttonStyle(MurmurButtonStyle(kind: .secondary, compact: true))
            .disabled(isBusy)
        case .idle:
            if installed {
                if isDraft {
                    VStack(spacing: 6) {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(DS.success)
                            Text(L("已安装"))
                        }
                        .font(DS.text(12, .semibold))
                        .foregroundStyle(DS.ink.opacity(0.74))
                        Button(action: onRequestRemove) {
                            Label(L("删除模型文件"), systemImage: "trash")
                                .font(DS.text(10.5, .medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(DS.muted)
                        .disabled(isBusy)
                        .help(L("删除模型文件"))
                    }
                    .frame(width: 116, alignment: .trailing)
                } else if isActive {
                    HStack(spacing: 5) {
                        if state.isEngineBusyLoading {
                            ProgressView().controlSize(.mini).scaleEffect(0.7)
                            Text(L("载入中"))
                        } else if case .failed = state.engineState {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(DS.ember)
                            Text(L("加载失败"))
                        } else {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(DS.success)
                            Text(L("正在使用"))
                        }
                    }
                    .font(DS.text(12, .semibold))
                    .foregroundStyle(DS.ink.opacity(0.74))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(width: 116)
                } else {
                    VStack(spacing: 6) {
                        Button(L("切换使用")) {
                            state.selectModel(model)
                        }
                        .buttonStyle(MurmurButtonStyle(kind: .secondary, compact: true))
                        .disabled(isBusy)
                        Button(action: onRequestRemove) {
                            Label(L("删除模型文件"), systemImage: "trash")
                                .font(DS.text(10.5, .medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(DS.muted)
                        .disabled(isBusy)
                        .help(L("删除模型文件"))
                    }
                    .frame(width: 116, alignment: .trailing)
                }
            } else {
                Button(isDraft ? L("下载") : L("下载并使用")) {
                    state.downloadModel(model)
                }
                .buttonStyle(MurmurButtonStyle(kind: isDraft ? .secondary : .primary, compact: true))
                .disabled(isBusy)
                .accessibilityLabel(isDraft
                    ? L("下载实时草稿模型 {name}", ["name": model.name])
                    : L("下载并使用 {name}", ["name": model.name]))
            }
        }
    }

    private func downloadProgress(progress: Double, received: Int64, total: Int64) -> some View {
        VStack(spacing: 8) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.lineSoft)
                    Capsule()
                        .fill(LinearGradient(colors: [DS.sageDeep, DS.ember], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(5, geometry.size.width * max(0.008, progress)))
                }
            }
            .frame(height: 6)

            HStack {
                Text(L("正在下载 {percent}% · {received} / {total}", [
                    "percent": "\(Int((progress * 100).rounded()))",
                    "received": ModelCatalog.formatBytes(received),
                    "total": ModelCatalog.formatBytes(total)
                ]))
                    .font(DS.mono(10.5, .regular))
                    .foregroundStyle(DS.muted)
                Spacer()
                Button(L("取消下载")) {
                    state.cancelDownload(model)
                }
                .buttonStyle(.plain)
                .font(DS.text(11.5, .semibold))
                .foregroundStyle(DS.muted)
            }
        }
        .padding(.top, 15)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DS.emberDeep)
                .padding(.top, 1)
            Text(message)
                .font(DS.text(12))
                .foregroundStyle(DS.emberDeep)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(L("关闭")) {
                state.dismissModelError(model)
            }
            .buttonStyle(.plain)
            .font(DS.text(11.5, .semibold))
            .foregroundStyle(DS.emberDeep.opacity(0.8))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(DS.emberSoft.opacity(0.7), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .padding(.top, 13)
    }
}
