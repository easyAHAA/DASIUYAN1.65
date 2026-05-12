// MainTabView.swift
// 参考图的底部 5 Tab 导航：小人簿 · 打小人 · 焚化 · 记录 · 我的
// - 主背景保持 `.paper` 基调
// - 选中色朱砂红 `C23A36`，未选中棕灰
// - 使用自定义 tab bar 替代默认 UITabBar（便于描边 + 衬线字体对齐参考图）

import SwiftUI

public enum MainTab: Int, CaseIterable, Identifiable {
    case book       // 小人簿（首页）
    case strike     // 打小人
    case cremate    // 焚化
    case records    // 记录
    case me         // 我的

    public var id: Int { rawValue }

    var title: String {
        switch self {
        case .book: return "小人簿"
        case .strike: return "打小人"
        case .cremate: return "焚化"
        case .records: return "记录"
        case .me: return "我的"
        }
    }

    var icon: String {
        switch self {
        case .book: return "book.pages.fill"
        case .strike: return "hand.raised.fill"
        case .cremate: return "flame.fill"
        case .records: return "clock.arrow.circlepath"
        case .me: return "person.crop.circle.fill"
        }
    }
}

struct MainTabView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var selected: MainTab = .book

    var body: some View {
        ZStack(alignment: .bottom) {
            DiffusedBackground(mode: env.backgroundSystem.current)
                .ignoresSafeArea()

            // 内容层
            Group {
                switch selected {
                case .book:    HomeView()
                case .strike:  StrikeEntryView()
                case .cremate: CremationEntryView()
                case .records: CremationHistoryView()
                case .me:      ProfileView()
                }
            }
            .environmentObject(env)
            .transition(.opacity)
            .padding(.bottom, 66) // 给底部 Tab Bar 留出空间

            PaperTabBar(selected: $selected)
        }
    }
}

// MARK: - 纸质底部 Tab Bar

struct PaperTabBar: View {
    @Binding var selected: MainTab

    private let accent = Color(red: 0.78, green: 0.22, blue: 0.20)
    private let idle   = Color(red: 0.45, green: 0.35, blue: 0.26)

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MainTab.allCases) { tab in
                tabItem(tab)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(
            // 纸白磨砂 + 顶部细分隔线
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white.opacity(0.92))
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color(red: 0.85, green: 0.78, blue: 0.68).opacity(0.45), lineWidth: 0.6)
            }
        )
        .shadow(color: Color(red: 0.3, green: 0.2, blue: 0.1).opacity(0.10), radius: 14, x: 0, y: -2)
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func tabItem(_ tab: MainTab) -> some View {
        let isSelected = selected == tab
        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                selected = tab
            }
        } label: {
            VStack(spacing: 3) {
                ZStack {
                    if isSelected {
                        Circle()
                            .fill(accent.opacity(0.13))
                            .frame(width: 38, height: 38)
                    }
                    Image(systemName: tab.icon)
                        .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? accent : idle)
                        .frame(width: 38, height: 38)
                }
                Text(tab.title)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .regular, design: .serif))
                    .foregroundStyle(isSelected ? accent : idle)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}
