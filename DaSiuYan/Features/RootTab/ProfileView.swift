// ProfileView.swift
// 底部 Tab「我的」：纸质卡片头像 + 统计 + 跳转设置 / 传统知识 / 隐私声明。
// 主要是对现有 SettingsView / KnowledgeTabView / CulturalDisclaimerView 的入口聚合。

import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var env: AppEnvironment

    @State private var showSettings = false
    @State private var showKnowledge = false
    @State private var showDisclaimer = false

    var body: some View {
        NavigationView {
            ZStack {
                DiffusedBackground(mode: env.backgroundSystem.current)

                ScrollView {
                    VStack(spacing: 18) {
                        header
                        statsCard
                        entriesCard
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 30)
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showSettings) {
                SettingsView().environmentObject(env)
            }
            .sheet(isPresented: $showKnowledge) {
                KnowledgeTabView().environmentObject(env)
            }
            .sheet(isPresented: $showDisclaimer) {
                CulturalDisclaimerView { showDisclaimer = false }
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color(red: 0.985, green: 0.965, blue: 0.92))
                    .frame(width: 76, height: 76)
                    .overlay(
                        Circle()
                            .stroke(Color(red: 0.85, green: 0.78, blue: 0.68), lineWidth: 0.8)
                    )
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(Color(red: 0.45, green: 0.35, blue: 0.26))
            }
            Text("我的")
                .font(.system(size: 20, weight: .bold, design: .serif))
                .foregroundStyle(Color(red: 0.20, green: 0.13, blue: 0.08))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
    }

    // MARK: - 统计

    private var statsCard: some View {
        let effigies = env.effigyManager.effigies
        let totalStrikes = effigies.reduce(0) { $0 + $1.strikeCount }
        let cremated = (try? env.storage.fetchAllCremations().count) ?? 0

        return HStack(spacing: 0) {
            statItem(title: "纸片人", value: "\(effigies.count)")
            Divider().frame(height: 34)
            statItem(title: "累计打击", value: "\(totalStrikes)")
            Divider().frame(height: 34)
            statItem(title: "已焚化", value: "\(cremated)")
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 8)
        .background(paperCardBackground)
    }

    private func statItem(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .serif))
                .foregroundStyle(Color(red: 0.20, green: 0.13, blue: 0.08))
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 入口

    private var entriesCard: some View {
        VStack(spacing: 0) {
            entryRow(icon: "book.closed", title: "传统知识", subtitle: "习俗 · 地区 · 历史 · 禁忌") {
                showKnowledge = true
            }
            Divider().padding(.leading, 58)
            entryRow(icon: "gearshape", title: "设置", subtitle: "音效 / 触觉 / 主题 / 背景") {
                showSettings = true
            }
            Divider().padding(.leading, 58)
            entryRow(icon: "scroll", title: "文化声明", subtitle: "本应用仅供娱乐与文化体验用途") {
                showDisclaimer = true
            }
        }
        .background(paperCardBackground)
    }

    private func entryRow(icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.78, green: 0.22, blue: 0.20).opacity(0.12))
                        .frame(width: 36, height: 36)
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color(red: 0.78, green: 0.22, blue: 0.20))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold, design: .serif))
                        .foregroundStyle(Color(red: 0.20, green: 0.13, blue: 0.08))
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var paperCardBackground: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color.white.opacity(0.82))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color(red: 0.85, green: 0.78, blue: 0.68).opacity(0.5), lineWidth: 0.6)
            )
            .shadow(color: Color(red: 0.5, green: 0.35, blue: 0.2).opacity(0.08), radius: 10, x: 0, y: 4)
    }
}
