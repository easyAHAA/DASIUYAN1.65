// StrikeEntryView.swift
// 底部 Tab「打小人」入口：展示所有可打击小人，点击进入 StrikeScene。
// 若还没小人，引导去小人簿新建。

import SwiftUI

struct StrikeEntryView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var selectedEffigy: PaperEffigy?
    @State private var showStrike = false

    private var effigies: [PaperEffigy] { env.effigyManager.effigies }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 16)
    ]

    var body: some View {
        NavigationView {
            ZStack {
                DiffusedBackground(mode: env.backgroundSystem.current)

                VStack(spacing: 0) {
                    header

                    if effigies.isEmpty {
                        emptyState
                    } else {
                        ScrollView {
                            LazyVGrid(columns: gridColumns, spacing: 16) {
                                ForEach(effigies) { effigy in
                                    StrikeTargetCard(
                                        effigy: effigy,
                                        thumbnail: env.storage.loadImage(relativePath: effigy.imageRelativePath ?? "")
                                    ) {
                                        selectedEffigy = effigy
                                        showStrike = true
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 16)
                            .padding(.bottom, 30)
                        }
                    }
                }
            }
            .navigationBarHidden(true)
            .background(
                NavigationLink(destination: strikeDestination, isActive: $showStrike) { EmptyView() }.hidden()
            )
        }
        .navigationViewStyle(.stack)
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text("打小人")
                .font(.system(size: 22, weight: .bold, design: .serif))
                .foregroundStyle(Color(red: 0.20, green: 0.13, blue: 0.08))
            Text("选择一个小人，开始打击")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
        .padding(.bottom, 6)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "hand.raised")
                .font(.system(size: 56))
                .foregroundStyle(.secondary.opacity(0.5))
            Text("还没有可打击的小人")
                .font(.system(size: 16, weight: .medium))
            Text("请先到「小人簿」新建一个纸片人")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var strikeDestination: some View {
        if let effigy = selectedEffigy {
            StrikeSceneView(effigy: effigy).environmentObject(env)
        } else {
            EmptyView()
        }
    }
}

// MARK: - 卡片

private struct StrikeTargetCard: View {
    let effigy: PaperEffigy
    let thumbnail: UIImage?
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(red: 0.985, green: 0.965, blue: 0.92))

                    if let img = thumbnail {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .padding(10)
                    } else {
                        PaperEffigyView(image: nil, hitPart: nil, hitSalt: 0, damage: effigy.damageState)
                            .padding(14)
                    }

                    // 受击值条
                    VStack {
                        Spacer()
                        HStack {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                            Text("\(effigy.damageState)%")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color(red: 0.78, green: 0.22, blue: 0.20).opacity(0.85)))
                        .padding(8)
                    }
                }
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(spacing: 2) {
                    Text(effigy.name)
                        .font(.system(size: 15, weight: .semibold, design: .serif))
                        .foregroundStyle(Color(red: 0.20, green: 0.13, blue: 0.08))
                        .lineLimit(1)
                    Text("已打击 \(effigy.strikeCount) 次")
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
    }
}
