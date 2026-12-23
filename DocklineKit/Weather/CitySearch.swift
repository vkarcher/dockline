import SwiftUI

/// Types a city, or asks the Mac for its position once; shared by the drawer and Settings.
struct CitySearch: View {
    let weather: WeatherService
    /// Called for the same city too, which changes nothing in the service.
    var onChoice: () -> Void = {}
    @State private var name = ""
    @State private var results: [WeatherPlace] = []
    @State private var problem: LocalizedStringResource?
    @State private var isBusy = false
    @State private var currentPlace = CurrentPlace()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField("Ville", text: $name, prompt: Text("Ville")).textFieldStyle(.roundedBorder).labelsHidden().onSubmit(search)
                Button("Chercher", action: search).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isBusy)
            }
            ForEach(results) { place in
                Button {
                    weather.choose(place)
                    results = []
                    name = ""
                    onChoice()
                } label: {
                    HStack {
                        Text(verbatim: place.name)
                        Text(verbatim: place.detail).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .lineLimit(1).contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(.secondary) }
            Button("Utiliser ma position", systemImage: "location", action: locate).buttonStyle(.link).disabled(isBusy)
        }
    }

    private func search() {
        run {
            guard let places = await WeatherService.places(named: name.trimmingCharacters(in: .whitespaces)) else {
                problem = "Recherche impossible. Vérifie ta connexion."
                return
            }
            results = places
            if places.isEmpty { problem = "Aucune ville trouvée." }
        }
    }

    private func locate() {
        run {
            do {
                weather.choose(try await currentPlace.find())
                onChoice()
            } catch CurrentPlace.Failure.denied {
                problem = "Position refusée dans Réglages Système. Tape ta ville."
            } catch {
                problem = "Position introuvable. Tape ta ville."
            }
        }
    }

    private func run(_ work: @escaping () async -> Void) {
        guard !isBusy else { return }
        isBusy = true
        problem = nil
        results = []
        Task {
            await work()
            isBusy = false
        }
    }
}
