// HomeView.swift
// 首页 — 悬浮弥散背景 + 顶部分组 Tab + LazyVGrid 卡片 + 底部悬浮「+」。
// 参考图：我的小人簿 / 小鬼 · 焚烟。
// Requirement 2 / 11 / 12.11 / 14.2 / 16.1。

import SwiftUI

enum HomeTab: String, CaseIterable, Identifiable {
    case active = "小鬼"
    case cremated = "焚烟"
    var id: String { rawValue }
}

struct HomeView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var selectedTab: HomeTab = .active
    @State private var showCreate = false
    @State private var showKnowledge = false
    @State private var showSettings = false
    @State private var showCulturalDisclaimer = false
    @State private var selectedEffigy: PaperEffigy?
    @State private var showStrike = false
    @State private var deleteTarget: PaperEffigy?
    @State private var cremationRecords: [CremationRecord] = []

    private var effigies: [PaperEffigy] { env.effigyManager.effigies }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 140, maximum: 180), spacing: 16)
    ]

    var body: some View {
        NavigationView {
            ZStack {
                DiffusedBackground(mode: env.backgroundSystem.current)

                VStack(spacing: 0) {
                    header
                    tabSwitcher
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                    content
                }

                if selectedTab == .active {
                    VStack {
                        Spacer()
                        createFloatingButton
                            .padding(.bottom, 32)
                    }
                }
            }
            .navigationBarHidden(true)
            .background(
                NavigationLink(destination: strikeDestination, isActive: $showStrike) { EmptyView() }.hidden()
            )
            .sheet(isPresented: $showCreate) {
                CreateEffigyView().environmentObject(env)
            }
            .sheet(isPresented: $showKnowledge) {
                KnowledgeTabView().environmentObject(env)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView().environmentObject(env)
            }
            .fullScreenCover(isPresented: $showCulturalDisclaimer) {
                CulturalDisclaimerView {
                    env.settingsService.update { $0.culturalDisclaimerShown = true }
                    showCulturalDisclaimer = false
                }
            }
            .alert(item: $deleteTarget) { target in
                Alert(
                    title: Text("删除 \(target.name)？"),
                    message: Text("此操作不可恢复"),
                    primaryButton: .destructive(Text("删除")) {
                        try? env.effigyManager.delete(id: target.id)
                    },
                    secondaryButton: .cancel(Text("取消"))
                )
            }
            .onAppear {
                env.effigyManager.refresh()
                reloadCremations()
                if !env.settingsService.settings.culturalDisclaimerShown {
                    showCulturalDisclaimer = true
                }
            }
            .onChange(of: selectedTab) { newValue in
                if newValue == .cremated {
                    reloadCremations()
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 顶部标题 + 功能入口

    private var header: some View {
        HStack(alignment: .center) {
            Button {
                // 占位返回
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color(red: 0.24, green: 0.13, blue: 0.07).opacity(0.6))
                    .frame(width: 40, height: 40)
                    .background(
                        Circle()
                            .fill(Color.white.opacity(0.75))
                            .overlay(Circle().stroke(Color(red: 0.85, green: 0.78, blue: 0.68).opacity(0.5), lineWidth: 0.6))
                    )
            }
            .buttonStyle(.plain)
            .opacity(0.0)
            .disabled(true)

            Spacer()

            VStack(spacing: 2) {
                Text("我的小人簿")
                    .font(.system(size: 22, weight: .bold, design: .serif))
                    .foregroundStyle(Color(red: 0.20, green: 0.13, blue: 0.08))
                Text("仅供娱乐与传统文化体验  ·  \(effigies.count) / 10")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 10) {
                iconButton(icon: "book.closed.fill") { showKnowledge = true }
                iconButton(icon: "gearshape.fill") { showSettings = true }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
    }

    private func iconButton(icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 34, height: 34)
                .foregroundStyle(Color(red: 0.24, green: 0.13, blue: 0.07).opacity(0.75))
                .background(
                    Circle()
                        .fill(Color.white.opacity(0.75))
                        .overlay(Circle().stroke(Color(red: 0.85, green: 0.78, blue: 0.68).opacity(0.5), lineWidth: 0.6))
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 分组切换

    private var tabSwitcher: some View {
        HStack(spacing: 6) {
            ForEach(HomeTab.allCases) { tab in
                tabPill(tab)
            }
        }
        .padding(4)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.55))
                .overlay(Capsule().stroke(Color(red: 0.85, green: 0.78, blue: 0.68).opacity(0.5), lineWidth: 0.6))
        )
        .padding(.horizontal, 60)
    }

    private func tabPill(_ tab: HomeTab) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                selectedTab = tab
            }
        } label: {
            Text(tab.rawValue)
                .font(.system(size: 14, weight: isSelected ? .semibold : .regular, design: .serif))
                .foregroundStyle(isSelected
                                 ? Color(red: 0.20, green: 0.13, blue: 0.08)
                                 : Color(red: 0.45, green: 0.35, blue: 0.26))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(isSelected ? Color.white : Color.clear)
                        .shadow(color: isSelected ? Color.black.opacity(0.06) : .clear, radius: 4, y: 2)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 内容

    @ViewBuilder
    private var content: some View {
        switch selectedTab {
        case .active:
            if effigies.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 16) {
                        ForEach(effigies) { effigy in
                            EffigyGridCard(
                                effigy: effigy,
                                thumbnail: env.storage.loadImage(relativePath: effigy.imageRelativePath ?? ""),
                                onTap: {
                                    selectedEffigy = effigy
                                    showStrike = true
                                },
                                onDelete: { deleteTarget = effigy }
                            )
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.7).combined(with: .opacity),
                                removal: .scale(scale: 0.7).combined(with: .opacity)
                            ))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 120)
                }
            }

        case .cremated:
            if cremationRecords.isEmpty {
                cremationEmptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(cremationRecords) { record in
                            CremationRecordRow(record: record)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 40)
                }
            }
        }
    }

    // MARK: - 悬浮「+ 新建」

    private var createFloatingButton: some View {
        Button {
            showCreate = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                Text("新建")
                    .font(.system(size: 14, weight: .semibold, design: .serif))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 13)
            .background(
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.78, green: 0.22, blue: 0.20),
                                Color(red: 0.65, green: 0.16, blue: 0.14)
                            ],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
            )
            .shadow(color: Color(red: 0.78, green: 0.22, blue: 0.20).opacity(0.35), radius: 14, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .disabled(!env.effigyManager.canCreateMore)
        .opacity(env.effigyManager.canCreateMore ? 1 : 0.4)
    }

    // MARK: - 空态

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.rectangle.stack")
                .font(.system(size: 56))
                .foregroundStyle(.secondary.opacity(0.6))
            Text("还没有小人")
                .font(.system(size: 16, weight: .medium))
            Text("点击右下角「+」创建第一个纸片人")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 80)
    }

    private var cremationEmptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "flame")
                .font(.system(size: 56))
                .foregroundStyle(.secondary.opacity(0.6))
            Text("尚无焚烟记录")
                .font(.system(size: 16, weight: .medium))
            Text("完成焚化仪式后，这里会出现历史记录")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 40)
    }

    // MARK: - 跳转目标

    @ViewBuilder
    private var strikeDestination: some View {
        if let effigy = selectedEffigy {
            StrikeSceneView(effigy: effigy).environmentObject(env)
        } else {
            EmptyView()
        }
    }

    // MARK: - 数据刷新

    private func reloadCremations() {
        cremationRecords = (try? env.storage.fetchAllCremations()) ?? []
    }
}

// MARK: - 小人卡片

private struct EffigyGridCard: View {
    let effigy: PaperEffigy
    let thumbnail: UIImage?
    let onTap: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                // 缩略图区域 —— 占大半，纸白底 + 内边距突出居中的小人
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(red: 0.985, green: 0.965, blue: 0.92))

                    if let img = thumbnail {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .padding(10)
                    } else {
                        // 占位：用默认卡通小人缩略版
                        PaperEffigyView(image: nil, hitPart: nil, hitSalt: 0, damage: effigy.damageState)
                            .padding(14)
                    }

                    // 最新徽标
                    if effigy.strikeCount == 0 {
                        VStack {
                            HStack {
                                Text("最新")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(Color(red: 0.78, green: 0.22, blue: 0.20)))
                                Spacer()
                            }
                            Spacer()
                        }
                        .padding(8)
                    }

                    // 破损徽标
                    if effigy.damageState >= 100 {
                        VStack {
                            HStack {
                                Spacer()
                                Text("已破损")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(Color.red.opacity(0.85)))
                            }
                            Spacer()
                        }
                        .padding(8)
                    }
                }
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                // 名字 + 日期
                VStack(spacing: 2) {
                    Text(effigy.name)
                        .font(.system(size: 15, weight: .semibold, design: .serif))
                        .foregroundStyle(Color(red: 0.20, green: 0.13, blue: 0.08))
                        .lineLimit(1)
                    Text(dateString)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 10)
            }
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white.opacity(0.75))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color(red: 0.85, green: 0.78, blue: 0.68).opacity(0.5), lineWidth: 0.6)
                    )
            )
            .shadow(color: Color(red: 0.5, green: 0.35, blue: 0.2).opacity(0.10), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private var dateString: String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: effigy.createdAt)
    }
}

// MARK: - 焚烟行

private struct CremationRecordRow: View {
    let record: CremationRecord

    var body: some View {
        GlassmorphicCard(cornerRadius: 16) {
            HStack(spacing: 14) {
                VStack(spacing: 2) {
                    Text(diceShort)
                        .font(.system(size: 22, weight: .black, design: .serif))
                        .foregroundStyle(diceColor)
                    Text(record.dice.chineseName)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 48)

                VStack(alignment: .leading, spacing: 4) {
                    Text(record.nameSnapshot)
                        .font(.system(size: 15, weight: .semibold))
                    Text(record.blessingText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    HStack(spacing: 10) {
                        Label("\(record.strikeCountAtCremation)", systemImage: "hand.tap")
                            .font(.caption2)
                        Text(record.createdAt, style: .date).font(.caption2)
                    }
                    .foregroundStyle(.tertiary)
                }

                Spacer()
            }
            .padding(14)
        }
    }

    private var diceShort: String {
        switch record.dice {
        case .sacred: return "圣"
        case .laughing: return "笑"
        case .yin: return "阴"
        }
    }

    private var diceColor: Color {
        switch record.dice {
        case .sacred: return .orange
        case .laughing: return .yellow
        case .yin: return .gray
        }
    }
}
