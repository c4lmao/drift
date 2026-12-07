//
//  DriftRootView.swift
//  Drift — the three tabs the user sees.
//

import SwiftUI

struct DriftRootView: View {
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            DriftMapView()
                .tabItem { Label("Map", systemImage: "map.fill") }
                .tag(0)

            DriftSavedView { place in
                tab = 0
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    NotificationCenter.default.post(name: .driftSelectPlace, object: place)
                }
            }
            .tabItem { Label("Places", systemImage: "star.fill") }
            .tag(1)

            DriftSetupView()
                .tabItem { Label("Setup", systemImage: "checklist") }
                .tag(2)
        }
        .onAppear {
            // Send first-time users straight to setup.
            if !DriftEngine.shared.pairingFileExists { tab = 2 }
        }
    }
}
