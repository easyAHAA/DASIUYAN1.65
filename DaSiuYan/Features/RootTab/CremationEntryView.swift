// CremationEntryView.swift
// 底部 Tab「焚化」入口：列出打得差不多的纸片人，点击进入 CremationScene。
// 和 StrikeEntryView 共享纸质卡片风格。

import SwiftUI

struct CremationEntryView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var selectedEffigy: PaperEffigy?
    @State private var showCremation = false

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
                                    CremationTargetCard(
                                        effigy: effigy,
                                        thumbnail: env.storage.loadImage(relativePath: effigy.imageRelativePath ?? "")
                                    ) {
                                        selectedEffigy = effigy
                                        showCremation = true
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
                NavigationLink(destination: cremationDestination, isActive: $showCremation) { EmptyView() }.hidden()
            )
        }
        .navigationViewStyle(.stack)
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text("焚化仪式")
                .font(.system(size: 22, weight: .bold, design: .serif))
                .foregroundStyle(Color(red: 0.20, green: 0.13, blue: 0.08))
            Text("选择一个小人，送入香炉")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
        .padding(.bottom, 6)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "flame")
                .font(.system(size: 56))
                .foregroundStyle(.secondary.opacity(0.5))
            Text("还没有可焚化的小人")
                .font(.system(size: 16, weight: .medium))
            Text("请先到「小人簿」新建并打击一个纸片人")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var cremationDestination: some View {
        if let effigy = selectedEffigy {
            CremationSceneView(effigy: effigy).environmentObject(env)
        } else {
            EmptyView()
        }
    }
}

// MARK: - 焚化卡片

private struct CremationTargetCard: View {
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

                    VStack {
                        Spacer()
                        HStack(spacing: 4) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                            Text("送走")
                                .font(.system(size: 11, weight: .semibold, design: .serif))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.orange.opacity(0.9)))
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
                    Text("累计打击 \(effigy.strikeCount) 次 · \(effigy.damageState)%")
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
