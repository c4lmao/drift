//
//  DriftMapView.swift
//  Drift — main screen: search, type coordinates, or tap the map, then Teleport.
//

import SwiftUI
import MapKit

struct DriftMapView: View {
    @ObservedObject private var engine = DriftEngine.shared
    @StateObject private var completer = LocationSearchCompleter()

    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var selected: DriftPlace?
    @State private var searchText = ""
    @State private var showCoordinateSheet = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack(alignment: .top) {
            map
            VStack(spacing: 10) {
                searchBar
                if searchFocused && !completer.results.isEmpty {
                    searchResults
                }
                statusPill
                Spacer()
                bottomCard
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
        .sheet(isPresented: $showCoordinateSheet) {
            CoordinateEntrySheet { place in
                select(place, zoom: true)
            }
            .presentationDetents([.height(320)])
        }
        .alert("Couldn't change location", isPresented: Binding(
            get: { engine.errorMessage != nil },
            set: { if !$0 { engine.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { engine.errorMessage = nil }
        } message: {
            Text(engine.errorMessage ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: .driftSelectPlace)) { note in
            if let place = note.object as? DriftPlace {
                select(place, zoom: true)
            }
        }
    }

    // MARK: Map

    private var map: some View {
        MapReader { proxy in
            Map(position: $position) {
                UserAnnotation()
                if let current = engine.currentPlace {
                    Annotation("You appear here", coordinate: current.coordinate) {
                        ZStack {
                            Circle().fill(.blue.opacity(0.25)).frame(width: 44, height: 44)
                            Circle().fill(.blue).frame(width: 18, height: 18)
                                .overlay(Circle().stroke(.white, lineWidth: 3))
                        }
                    }
                }
                if let selected, selected.coordinate.latitude != engine.currentPlace?.latitude
                    || selected.coordinate.longitude != engine.currentPlace?.longitude {
                    Marker(selected.name, systemImage: "mappin", coordinate: selected.coordinate)
                        .tint(.red)
                }
            }
            .mapControls {
                MapUserLocationButton()
                MapCompass()
            }
            .onTapGesture { point in
                searchFocused = false
                guard let coordinate = proxy.convert(point, from: .local) else { return }
                let place = DriftPlace(name: "Dropped pin", latitude: coordinate.latitude, longitude: coordinate.longitude)
                select(place, zoom: false)
                nameFromAddress(place)
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }

    // MARK: Search

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search a place or address", text: $searchText)
                .focused($searchFocused)
                .submitLabel(.search)
                .onChange(of: searchText) { _, text in completer.update(query: text) }
                .onSubmit { runSearch(searchText) }
            if !searchText.isEmpty {
                Button { searchText = ""; completer.update(query: "") } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }
            Divider().frame(height: 22)
            Button { showCoordinateSheet = true } label: {
                Image(systemName: "number")
                    .font(.headline)
            }
            .accessibilityLabel("Type coordinates")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }

    private var searchResults: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(completer.results.prefix(6).enumerated()), id: \.offset) { _, result in
                    Button {
                        resolve(result)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.title).font(.body).foregroundStyle(.primary)
                            if !result.subtitle.isEmpty {
                                Text(result.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                    Divider()
                }
            }
        }
        .frame(maxHeight: 280)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: Status

    @ViewBuilder
    private var statusPill: some View {
        HStack(spacing: 8) {
            switch engine.status {
            case .real:
                Circle().fill(.green).frame(width: 9, height: 9)
                Text("Real location").font(.subheadline.weight(.semibold))
            case .working:
                ProgressView().controlSize(.small)
                Text("Working…").font(.subheadline.weight(.semibold))
            case .spoofing(let place):
                Circle().fill(.blue).frame(width: 9, height: 9)
                Text("Spoofing: \(place.name)").font(.subheadline.weight(.semibold)).lineLimit(1)
                if let end = engine.killswitchEndsAt {
                    Text(end, style: .timer).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
    }

    // MARK: Bottom card

    private var bottomCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let selected {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(selected.name).font(.headline).lineLimit(2)
                        Text(selected.coordinateText).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        engine.toggleBookmark(selected)
                    } label: {
                        Image(systemName: engine.isBookmarked(selected) ? "star.fill" : "star")
                            .font(.title3)
                            .foregroundStyle(.yellow)
                    }
                    .accessibilityLabel("Save place")
                }

                Button {
                    searchFocused = false
                    engine.teleport(to: selected)
                } label: {
                    Label("Teleport here", systemImage: "location.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .disabled(engine.status == .working)
            } else {
                Text("Search, type coordinates with the # button, or tap the map to pick a spot.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if engine.isSpoofing {
                Button(role: .destructive) {
                    engine.stop()
                } label: {
                    Label("Stop – go back to my real location", systemImage: "xmark.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle(radius: 14))
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
    }

    // MARK: Actions

    private func select(_ place: DriftPlace, zoom: Bool) {
        selected = place
        if zoom {
            withAnimation {
                position = .region(MKCoordinateRegion(
                    center: place.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
                ))
            }
        }
    }

    private func resolve(_ completion: MKLocalSearchCompletion) {
        searchFocused = false
        let request = MKLocalSearch.Request(completion: completion)
        MKLocalSearch(request: request).start { response, _ in
            guard let item = response?.mapItems.first else { return }
            let coordinate = item.placemark.coordinate
            let place = DriftPlace(
                name: item.name ?? completion.title,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
            DispatchQueue.main.async {
                searchText = place.name
                select(place, zoom: true)
            }
        }
    }

    private func runSearch(_ text: String) {
        if let coordinate = CoordinateParser.parse(text) {
            select(DriftPlace(name: "Custom coordinates", latitude: coordinate.latitude, longitude: coordinate.longitude), zoom: true)
            return
        }
        if let first = completer.results.first {
            resolve(first)
        }
    }

    private func nameFromAddress(_ place: DriftPlace) {
        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        CLGeocoder().reverseGeocodeLocation(location) { placemarks, _ in
            guard let mark = placemarks?.first else { return }
            let name = [mark.name, mark.locality].compactMap { $0 }.first ?? "Dropped pin"
            DispatchQueue.main.async {
                if selected?.id == place.id {
                    selected?.name = name
                }
            }
        }
    }
}

// MARK: - Coordinate entry

struct CoordinateEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    let onDone: (DriftPlace) -> Void

    @State private var latitude = ""
    @State private var longitude = ""
    @State private var pasted = ""

    private var parsed: CLLocationCoordinate2D? {
        if let lat = Double(latitude.trimmingCharacters(in: .whitespaces)),
           let lon = Double(longitude.trimmingCharacters(in: .whitespaces)),
           (-90...90).contains(lat), (-180...180).contains(lon) {
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Latitude (e.g. 40.7128)", text: $latitude)
                        .keyboardType(.numbersAndPunctuation)
                    TextField("Longitude (e.g. -74.0060)", text: $longitude)
                        .keyboardType(.numbersAndPunctuation)
                } footer: {
                    Text("Tip: copy a pin from Google Maps (\"40.7128, -74.0060\") and tap Paste.")
                }
                Section {
                    Button {
                        if let text = UIPasteboard.general.string,
                           let coordinate = CoordinateParser.parse(text) {
                            latitude = String(coordinate.latitude)
                            longitude = String(coordinate.longitude)
                        }
                    } label: {
                        Label("Paste from clipboard", systemImage: "doc.on.clipboard")
                    }
                }
            }
            .navigationTitle("Enter coordinates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Go") {
                        guard let parsed else { return }
                        onDone(DriftPlace(name: "Custom coordinates", latitude: parsed.latitude, longitude: parsed.longitude))
                        dismiss()
                    }
                    .disabled(parsed == nil)
                }
            }
        }
    }
}

extension Notification.Name {
    static let driftSelectPlace = Notification.Name("drift.selectPlace")
}
