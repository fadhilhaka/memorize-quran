import SwiftUI
import QuranCore

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var repository: ContentRepository
    @EnvironmentObject private var hifz: HifzStore
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section {
                TextField("https://your-worker.example.workers.dev", text: $settings.apiBaseURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { repository.clearMemory() }
            } header: {
                Text("Content server")
            } footer: {
                Text("The address of your Quran Foundation proxy. The app never holds the API secret itself; see the README.")
            }

            Section("Recitation") {
                if repository.reciters.isEmpty {
                    HStack {
                        Text("Reciter")
                        Spacer()
                        Text(settings.reciterName).foregroundStyle(.secondary)
                    }
                    if let error = repository.reciterError {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                } else {
                    Picker("Reciter", selection: $settings.reciterID) {
                        ForEach(repository.reciters) { reciter in
                            Text(reciter.name).tag(reciter.id)
                        }
                    }
                    .onChange(of: settings.reciterID) { _, newID in
                        if let r = repository.reciters.first(where: { $0.id == newID }) {
                            settings.reciterName = r.name
                        }
                        repository.clearMemory()
                    }
                }
                Picker("Translation", selection: $settings.translationID) {
                    ForEach(AppSettings.translationChoices, id: \.id) { choice in
                        Text(choice.name).tag(choice.id)
                    }
                }
                Toggle("Show translation", isOn: $settings.showTranslation)
            }

            Section {
                Picker("Order", selection: Binding(
                    get: { hifz.progress.path },
                    set: { hifz.setPath($0) })) {
                    Text("From An-Nas backward").tag(MemorizationPath.fromEnd)
                    Text("From Al-Fatihah forward").tag(MemorizationPath.fromStart)
                }
                Stepper("New ayahs a day: \(hifz.progress.dailyNewAyahs)",
                        value: Binding(get: { hifz.progress.dailyNewAyahs },
                                       set: { hifz.setDailyNewAyahs($0) }),
                        in: 1...30)
                Toggle("Spoken cues", isOn: $settings.memorization.spokenCues)
            } header: {
                Text("Memorization")
            } footer: {
                Text("Spoken cues tell you which ayah is next and when to recite, so you can keep your eyes on the road.")
            }

            Section("Credits") {
                Text("Text, translations and recitations come from the Quran Foundation API. Recitation by \(settings.reciterName).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button("Reset memorization progress", role: .destructive) { confirmReset = true }
            }
        }
        .navigationTitle("Settings")
        .task { if repository.reciters.isEmpty { await repository.loadReciters() } }
        .confirmationDialog("Reset all progress?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { hifz.resetAll() }
        } message: {
            Text("This removes every memorized passage and its review schedule. It can't be undone.")
        }
    }
}
