import AVFoundation
import SwiftUI

/// Picks the correction for the headphones that are connected.
struct HeadphonesView: View {
    @Environment(AppServices.self) private var services
    @State private var output = SystemControls.headphones
    @State private var query = ""
    @FocusState private var isFocused: Bool
    @State private var models: [HeadphoneModel] = []
    @State private var isSearching = false
    @State private var problem: String?
    /// The one whose profile is being fetched.
    @State private var chosen: HeadphoneModel?

    var body: some View {
        WaveScrollPage {
            if let output {
                current(output)
                search(output)
            } else {
                ContentUnavailableView(
                    L("No Headphones", "Наушники не подключены"), systemImage: "headphones",
                    description: Text(L(
                        "Connect your headphones to choose a profile for them. It comes back whenever you connect them again.",
                        "Подключите наушники, чтобы выбрать профиль. При следующем подключении он включится автоматически."
                    ))
                )
            }
        }
        .navigationTitle(L("Headphones", "Наушники"))
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            output = SystemControls.headphones
        }
        .task(id: query) { await find() }
        .task(id: chosen) { await fetch() }
    }

    private func current(_ output: String) -> some View {
        ConnectedGroup(title: output, footer: L(
            "Measurements by the AutoEq project. Works along with the equalizer, but not with Dolby Atmos.",
            "Измерения выполнены проектом AutoEq. Профиль работает вместе с эквалайзером и несовместим с Dolby Atmos."
        )) {
            if let profile = services.settings.headphones[output] {
                HeadphoneRow(model: profile.model) { Image(systemName: "checkmark").fontWeight(.bold).accessibilityLabel(L("In use", "Профиль используется")) }
                Button(L("Remove Profile", "Удалить профиль"), role: .destructive) { services.settings.headphones[output] = nil }
                    .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget, alignment: .leading)
            } else {
                Text(L("No profile", "Профиль не выбран")).foregroundStyle(Color.waveSecondary)
            }
        }
    }

    private func search(_ output: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            WaveSectionTitle(L("Find a Profile", "Поиск профиля"))
            WaveSearchField(hint: L("Brand and model", "Марка и модель"), text: $query, isFocused: $isFocused, isBusy: isSearching)
            if let problem { ProblemLabel(problem) }
            ConnectedGroup {
                ForEach(models) { model in
                    Button { chosen = model } label: {
                        HeadphoneRow(model: model) { if chosen == model { ProgressView() } }.contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .disabled(chosen != nil)
        }
    }

    private func find() async {
        problem = nil
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            models = []
            isSearching = false
            return
        }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        isSearching = true
        do {
            let found = try await services.headphones.models(matching: query)
            guard !Task.isCancelled else { return }
            models = found
            if found.isEmpty { problem = L("Nobody has measured headphones with this name.", "Для этих наушников нет измерений.") }
        } catch {
            guard !Task.isCancelled else { return }
            problem = displayError(error)
        }
        isSearching = false
    }

    private func fetch() async {
        guard let chosen, let output else { return }
        do {
            let profile = try await services.headphones.profile(of: chosen)
            guard !Task.isCancelled else { return }
            services.settings.headphones[output] = profile
        } catch {
            guard !Task.isCancelled else { return }
            problem = displayError(error)
        }
        self.chosen = nil
    }
}

private struct HeadphoneRow<Trailing: View>: View {
    let model: HeadphoneModel
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.name)
                Text(model.source).font(.footnote).foregroundStyle(Color.waveSecondary)
            }
            Spacer(minLength: 0)
            trailing
        }
    }
}
