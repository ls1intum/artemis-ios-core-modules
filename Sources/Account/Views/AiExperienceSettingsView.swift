//
//  AiExperienceSettingsView.swift
//  ArtemisCore
//
//  Created by Senan Aslan on 13.06.26.
//

import Common
import DesignLibrary
import SafariServices
import SharedModels
import SwiftUI

public struct AiExperienceSettingsView: View {
    @State private var viewModel = AiExperienceSettingsViewModel()
    @State private var isLearnMorePresented = false
    @Environment(\.dismiss) var dismiss

    /// Called after the user changes their AI selection, with the new value.
    /// Lets a presenting screen (e.g. the Iris consent gate) react without observing the cached account.
    private let onSelectionChange: ((AiSelectionDecision?) -> Void)?

    public init(onSelectionChange: ((AiSelectionDecision?) -> Void)? = nil) {
        self.onSelectionChange = onSelectionChange
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { viewModel.error != nil }, set: { if !$0 { viewModel.error = nil } })
    }

    private let options: [AiSelectionDecision] = [.cloudAI, .localAI, .noAI]

    public var body: some View {
        Form {
            Section {
                ForEach(options, id: \.self) { option in
                    Button {
                        Task {
                            await viewModel.select(option)
                            onSelectionChange?(viewModel.selection)
                        }
                    } label: {
                        row(for: option)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(viewModel.isSelected(option) ? .isSelected : [])
                    .disabled(viewModel.isLoading)
                }
            } header: {
                VStack(alignment: .leading, spacing: .s) {
                    Text(.aiExperienceHeader)
                        .font(.headline)
                    Text(.aiExperienceSubtitle)
                        .font(.subheadline)
                }
            } footer: {
                VStack(alignment: .leading, spacing: .s) {
                    Text(.aiExperienceFooter)
                    if viewModel.infoURL != nil {
                        Button(.aiLearnMoreLink) {
                            isLearnMorePresented = true
                        }
                        .font(.footnote)
                    }
                    if let timestamp = viewModel.selectionTimestamp {
                        Text("\(String(localized: .aiLastChangedLabel)) \(Text(timestamp, style: .date))")
                    }
                }
            }
        }
        .navigationTitle(.aiExperienceNavigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isLearnMorePresented) {
            if let infoURL = viewModel.infoURL {
                SafariView(url: infoURL)
                    .ignoresSafeArea()
            }
        }
        .task { await viewModel.load() }
        .loadingIndicator(isLoading: $viewModel.isLoading)
        .alert(viewModel.error?.title ?? "", isPresented: errorBinding) {
            Button(.close, role: .cancel) {}
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(.close) {
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private func row(for option: AiSelectionDecision) -> some View {
        HStack(alignment: .top, spacing: .m) {
            Image(systemName: icon(for: option))
                .font(.title3)
                .frame(width: 28)
                .foregroundStyle(option == .noAI ? Color.secondary : Color.accentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: .xs) {
                HStack(spacing: .s) {
                    Text(title(for: option))
                        .font(.headline)
                    badge(for: option)
                }
                Text(description(for: option))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if let features = features(for: option) {
                    featureBox(features)
                }
            }

            // Always reserve space for the checkmark so the text column keeps a
            // constant width and does not reflow when the selection changes.
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .opacity(viewModel.isSelected(option) ? 1 : 0)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
    }

    private func icon(for option: AiSelectionDecision) -> String {
        switch option {
        case .cloudAI: "cloud.fill"
        case .localAI: "building.columns.fill"
        case .noAI: "nosign"
        }
    }

    private func title(for option: AiSelectionDecision) -> String {
        switch option {
        case .cloudAI: String(localized: .aiCloudTitle)
        case .localAI: String(localized: .aiLocalTitle)
        case .noAI: String(localized: .aiNoneTitle)
        }
    }

    private func description(for option: AiSelectionDecision) -> String {
        switch option {
        case .cloudAI: String(localized: .aiCloudDescription)
        case .localAI: String(localized: .aiLocalDescription)
        case .noAI: String(localized: .aiNoneDescription)
        }
    }

    @ViewBuilder
    private func badge(for option: AiSelectionDecision) -> some View {
        switch option {
        case .cloudAI:
            badgeLabel(.aiRecommendedBadge, color: .accentColor)
        case .localAI:
            badgeLabel(.aiExperimentalBadge, color: .orange)
        case .noAI:
            EmptyView()
        }
    }

    private func badgeLabel(_ text: LocalizedStringResource, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, .s)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private struct AiFeature: Hashable {
        let text: String
        let systemName: String
        let color: Color
    }

    private func features(for option: AiSelectionDecision) -> [AiFeature]? {
        switch option {
        case .cloudAI:
            [
                AiFeature(text: String(localized: .aiCloudFeatureLLM), systemName: "checkmark", color: .green),
                AiFeature(text: String(localized: .aiCloudFeatureQuality), systemName: "checkmark", color: .green),
                AiFeature(text: String(localized: .aiCloudFeatureSpeed), systemName: "checkmark", color: .green),
                AiFeature(text: String(localized: .aiCloudFeatureGdpr), systemName: "checkmark", color: .green),
                AiFeature(text: String(localized: .aiCloudFeatureData), systemName: "checkmark", color: .green)
            ]
        case .localAI:
            [
                AiFeature(text: String(localized: .aiLocalFeatureLLM), systemName: "checkmark", color: .green),
                AiFeature(text: String(localized: .aiLocalFeatureQuality), systemName: "info.circle", color: .secondary),
                AiFeature(text: String(localized: .aiLocalFeatureSpeed), systemName: "info.circle", color: .secondary),
                AiFeature(text: String(localized: .aiLocalFeatureProcessing), systemName: "checkmark", color: .green),
                AiFeature(text: String(localized: .aiLocalFeatureData), systemName: "checkmark", color: .green)
            ]
        case .noAI:
            nil
        }
    }

    private func featureBox(_ features: [AiFeature]) -> some View {
        VStack(alignment: .leading, spacing: .m) {
            ForEach(features, id: \.self) { feature in
                HStack(alignment: .firstTextBaseline, spacing: .m) {
                    Image(systemName: feature.systemName)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(feature.color)
                        .accessibilityHidden(true)
                    Text(feature.text)
                        .font(.subheadline.weight(.medium))
                }
            }
        }
        .padding(.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: .m))
        .padding(.top, .s)
    }
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
