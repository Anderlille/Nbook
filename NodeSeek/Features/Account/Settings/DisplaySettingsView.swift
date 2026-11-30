import SwiftUI

/// Controls how much chrome post cards and reply bubbles carry, and what the feed shows on them.
struct DisplaySettingsView: View {
    @AppStorage(DisplaySettings.density) private var density: ForumDensity = .relaxed
    @AppStorage(DisplaySettings.showsAvatar) private var showsAvatar = true
    @AppStorage(DisplaySettings.showsViewCount) private var showsViewCount = true
    @AppStorage(DisplaySettings.showsCategory) private var showsCategory = true
    @AppStorage(DisplaySettings.titleLines) private var titleLines = 3

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: AccountSettingsMetrics.rowSpacing) {
                        SeekIconTile(symbol: .inkFormatText)
                        VStack(alignment: .leading, spacing: AccountSettingsMetrics.rowLineSpacing) {
                            Text("排版密度")
                                .foregroundStyle(Color.seekInk)
                            Text(density.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    SeekSegmentedPicker(
                        title: "排版密度",
                        selection: $density,
                        options: ForumDensity.allCases,
                        label: \.title
                    )
                    .accessibilityIdentifier("display-density-picker")
                    DensityPreview(density: density)
                }
                .padding(.vertical, 2)
                .settingsRowStyle(alignSeparator: false)
            } header: {
                SeekSectionTitle(title: "气泡与间距", detail: "列表和楼层同时生效")
            } footer: {
                Text("「紧凑」缩小圆角与内边距；「精巧」是紧凑的 70%；「极简」去掉气泡背景，改用分隔线区分帖子。")
            }

            Section {
                Toggle(isOn: $showsAvatar) {
                    SettingsRowContent(
                        title: "显示头像",
                        subtitle: "关闭后卡片只保留作者名",
                        symbol: .inkProfile
                    )
                }
                .tint(Color.seekGreen)
                .accessibilityIdentifier("display-toggle-avatar")
                .settingsRowStyle(alignSeparator: false)

                Toggle(isOn: $showsViewCount) {
                    SettingsRowContent(
                        title: "显示浏览数",
                        subtitle: "卡片底部是否显示阅读量",
                        symbol: .inkReadCount
                    )
                }
                .tint(Color.seekGreen)
                .accessibilityIdentifier("display-toggle-views")
                .settingsRowStyle()

                Toggle(isOn: $showsCategory) {
                    SettingsRowContent(
                        title: "显示版块标签",
                        subtitle: "卡片右下角的分类胶囊",
                        symbol: .inkAllBoards
                    )
                }
                .tint(Color.seekGreen)
                .accessibilityIdentifier("display-toggle-category")
                .settingsRowStyle()

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: AccountSettingsMetrics.rowSpacing) {
                        SeekIconTile(symbol: .inkFormatText)
                        VStack(alignment: .leading, spacing: AccountSettingsMetrics.rowLineSpacing) {
                            Text("标题行数")
                                .foregroundStyle(Color.seekInk)
                            Text("超出后以省略号结尾")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    SeekSegmentedPicker(
                        title: "标题行数",
                        selection: $titleLines,
                        options: [1, 2, 3],
                        label: { "\($0) 行" }
                    )
                    .accessibilityIdentifier("display-title-lines-picker")
                }
                .padding(.vertical, 2)
                .settingsRowStyle(alignSeparator: false)
            } header: {
                SeekSectionTitle(title: "卡片内容")
            } footer: {
                Text("只影响帖子列表；帖子详情里的正文不受影响。")
            }
        }
        .seekGroupedList()
        .contentMargins(.top, 12, for: .scrollContent)
        .navigationTitle("排版与显示")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}

/// Two skeleton cards drawn with the live metrics, so the picker's effect is visible before leaving.
private struct DensityPreview: View {
    let density: ForumDensity
    @AppStorage(DisplaySettings.showsAvatar) private var showsAvatar = true
    @AppStorage(DisplaySettings.showsViewCount) private var showsViewCount = true
    @AppStorage(DisplaySettings.showsCategory) private var showsCategory = true

    var body: some View {
        VStack(spacing: max(density.rowVerticalInset, 2) * 2) {
            ForEach(0..<2, id: \.self) { index in
                card(showsMetadata: index == 0)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color.seekCanvas, in: .rect(cornerRadius: 14))
        .accessibilityHidden(true)
    }

    private func card(showsMetadata: Bool) -> some View {
        VStack(alignment: .leading, spacing: density.rowContentSpacing) {
            HStack(spacing: 8) {
                if showsAvatar {
                    Circle().fill(Color.seekTray).frame(width: 16, height: 16)
                }
                RoundedRectangle(cornerRadius: 3).fill(Color.seekTray).frame(width: 56, height: 9)
                Spacer(minLength: 0)
            }
            RoundedRectangle(cornerRadius: 3).fill(Color.seekInk.opacity(0.45)).frame(height: 11)
            if showsMetadata {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 3).fill(Color.seekTray).frame(width: 34, height: 8)
                    if showsViewCount {
                        RoundedRectangle(cornerRadius: 3).fill(Color.seekTray).frame(width: 30, height: 8)
                    }
                    Spacer(minLength: 0)
                    if showsCategory {
                        Capsule().fill(Color.seekGreen.opacity(0.12)).frame(width: 34, height: 12)
                    }
                }
            }
        }
        .padding(density.rowPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if density.showsCardBackground {
                RoundedRectangle(cornerRadius: density.rowCornerRadius, style: .continuous)
                    .fill(Color.seekCard)
            }
        }
        .overlay(alignment: .bottom) {
            if !density.showsCardBackground {
                Rectangle().fill(Color.seekHairline).frame(height: 0.5)
            }
        }
    }
}
