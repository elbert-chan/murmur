import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var state: AppState
    @StateObject private var queryState = ViewState("")
    @StateObject private var clearState = ViewState(false)

    private var query: String {
        get { queryState.value }
        nonmutating set { queryState.value = newValue }
    }

    private var showingClear: Bool {
        get { clearState.value }
        nonmutating set { clearState.value = newValue }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filtered: [HistoryEntry] {
        guard !trimmedQuery.isEmpty else { return state.history }
        return state.history.filter { $0.text.localizedCaseInsensitiveContains(trimmedQuery) }
    }

    private var groups: [(day: Date, entries: [HistoryEntry])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filtered) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in
            (day, grouped[day]?.sorted(by: { $0.date > $1.date }) ?? [])
        }
    }

    private var subtitle: String {
        if state.history.isEmpty {
            return L("每一句听写都会留在这里，方便回看或再复制。它们只保存在这台 Mac 上。")
        }
        return L("共 {count} 条 · 文字只保存在这台 Mac 上，录音从不写入磁盘。", ["count": "\(state.history.count)"])
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(title: L("你说过的，都在这里。"), subtitle: subtitle)
                toolbar

                if state.history.isEmpty {
                    emptyHistory
                } else if filtered.isEmpty {
                    emptySearch
                } else {
                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                            historyGroup(day: group.day, entries: group.entries)
                        }
                    }
                }

                if !state.history.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(L("历史只以文字形式保存。清空后会立即从本机删除。"))
                            .font(DS.text(11.5))
                    }
                    .foregroundStyle(DS.muted.opacity(0.9))
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 42)
            .padding(.top, 45)
            .padding(.bottom, 36)
            .pageFrame(maxWidth: 940)
        }
        .scrollIndicators(.hidden)
        .background(DS.paper)
        .confirmationDialog(
            L("清空全部听写历史？"),
            isPresented: $clearState.value,
            titleVisibility: .visible
        ) {
            Button(L("清空历史"), role: .destructive) {
                state.clearHistory()
                query = ""
            }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("这会在本机永久删除 {count} 条记录，无法恢复。模型和偏好设置不会受影响。", ["count": "\(state.history.count)"]))
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DS.muted)
                TextField(L("搜索听写内容"), text: $queryState.value)
                    .textFieldStyle(.plain)
                    .font(DS.text(13))
                    .foregroundStyle(DS.ink)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(DS.faint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("清除搜索"))
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .frame(maxWidth: 330)
            .background(DS.panel, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(DS.line.opacity(0.9), lineWidth: 1)
            }

            if !trimmedQuery.isEmpty && !state.history.isEmpty {
                Text(L("{count} 条匹配", ["count": "\(filtered.count)"]))
                    .font(DS.text(12))
                    .foregroundStyle(DS.muted)
            }

            Spacer()

            if !state.history.isEmpty {
                Button {
                    showingClear = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "trash")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(L("清空历史"))
                    }
                }
                .buttonStyle(MurmurButtonStyle(kind: .quiet, compact: true))
                .foregroundStyle(DS.muted)
            }
        }
    }

    private var emptyHistory: some View {
        VStack(alignment: .center, spacing: 13) {
            ZStack {
                Circle().fill(DS.sageSoft)
                Image(systemName: "text.quote")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(DS.sageDeep)
            }
            .frame(width: 54, height: 54)

            VStack(spacing: 5) {
                Text(L("还没有听写记录"))
                    .font(DS.display(18, .semibold))
                    .foregroundStyle(DS.ink)
                Text(L("按住 {key} 说第一句话，它会被留在这里。", ["key": state.currentKeyGlyph]))
                    .font(DS.text(13))
                    .foregroundStyle(DS.muted)
            }

            Button {
                state.toggleManualDictation()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "mic.fill").font(.system(size: 10.5, weight: .semibold))
                    Text(state.isManualRecording ? L("说完了，转写") : L("试说一句"))
                }
            }
            .buttonStyle(MurmurButtonStyle(kind: .primary, compact: true))
            .disabled(state.activity == .recording && !state.isManualRecording)
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 54)
        .panel(cornerRadius: 20)
    }

    private var emptySearch: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(DS.faint)
            Text(L("没有找到包含“{query}”的记录。", ["query": trimmedQuery]))
                .font(DS.text(14, .semibold))
                .foregroundStyle(DS.ink)
            Text(L("试试更短的关键词，或者清除搜索查看全部记录。"))
                .font(DS.text(12.5))
                .foregroundStyle(DS.muted)
            Button(L("清除搜索")) {
                query = ""
            }
            .buttonStyle(MurmurButtonStyle(kind: .secondary, compact: true))
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .panel(cornerRadius: 20)
    }

    private func historyGroup(day: Date, entries: [HistoryEntry]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(dayLabel(day))
                    .font(DS.text(12.5, .semibold))
                    .foregroundStyle(DS.muted)
                Spacer()
                Text(L("{count} 条", ["count": "\(entries.count)"]))
                    .font(DS.text(11))
                    .foregroundStyle(DS.faint)
            }
            .padding(.horizontal, 2)

            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    HistoryRow(entry: entry)
                    if index < entries.count - 1 {
                        SettingDivider()
                    }
                }
            }
            .panel(cornerRadius: 18)
        }
    }

    private func dayLabel(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return L("今天") }
        if calendar.isDateInYesterday(day) { return L("昨天") }
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.setLocalizedDateFormatFromTemplate("MMMdEEEE")
        return formatter.string(from: day)
    }
}

private struct HistoryRow: View {
    @EnvironmentObject var state: AppState
    let entry: HistoryEntry

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: entry.date)
    }

    private var methodIcon: String {
        switch entry.insertMethod {
        case "inserted": return "text.cursor"
        case "copiedForManualPaste", "copied": return "doc.on.clipboard"
        default: return "text.cursor"
        }
    }

    private var methodText: String {
        switch entry.insertMethod {
        case "inserted": return L("已写入")
        case "copiedForManualPaste": return L("已复制")
        case "copied": return L("已复制")
        default: return L("已写入")
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(entry.text)
                    .font(DS.text(14))
                    .foregroundStyle(DS.ink)
                    .lineSpacing(3.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                HStack(spacing: 7) {
                    Text(timeText)
                        .font(DS.mono(10.5, .regular))
                    Text("·").foregroundStyle(DS.faint)
                    Text(ModelCatalog.model(for: entry.modelID)?.name ?? L("本地模型"))
                    Text("·").foregroundStyle(DS.faint)
                    Text(durationLabel(entry.duration))
                    Text("·").foregroundStyle(DS.faint)
                    HStack(spacing: 3) {
                        Image(systemName: methodIcon)
                            .font(.system(size: 9.5, weight: .medium))
                        Text(methodText)
                    }
                }
                .font(DS.text(11))
                .foregroundStyle(DS.muted.opacity(0.95))
            }

            Spacer(minLength: 8)

            HStack(spacing: 2) {
                Button {
                    state.copyHistoryEntry(entry)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(RoundIconButtonStyle(tint: DS.muted, width: 28, height: 28))
                .help(L("复制这段文字"))
                .accessibilityLabel(L("复制这段文字"))

                Button {
                    state.deleteHistoryEntry(entry)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(RoundIconButtonStyle(tint: DS.muted, width: 28, height: 28))
                .help(L("删除这条记录"))
                .accessibilityLabel(L("删除这条记录"))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }
}
