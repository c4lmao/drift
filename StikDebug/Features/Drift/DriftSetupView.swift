//
//  DriftSetupView.swift
//  Drift — a plain-English checklist for the one-time setup.
//

import SwiftUI
import UniformTypeIdentifiers

struct DriftSetupView: View {
    @ObservedObject private var engine = DriftEngine.shared
    @ObservedObject private var tunnel = TunnelManager.shared
    @ObservedObject private var mounting = MountingProgress.shared

    @State private var showPicker = false
    @State private var importMessage: String?
    @State private var refresh = UUID()
    @State private var showAdvanced = false

    private let killswitchChoices = [0, 15, 30, 60, 120, 240]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    step(
                        number: 1,
                        title: "Developer Mode is on",
                        detail: "iPhone Settings → Privacy & Security → Developer Mode → On. Your iPhone restarts once.",
                        done: nil
                    )

                    step(
                        number: 2,
                        title: "Pairing file added",
                        detail: engine.pairingFileExists
                            ? "Found. You only need to redo this if you change your iPhone passcode."
                            : "Made on your PC with iloader during setup. Tap below to pick it from Files.",
                        done: engine.pairingFileExists
                    )
                    Button {
                        showPicker = true
                    } label: {
                        Label(engine.pairingFileExists ? "Replace pairing file" : "Import pairing file", systemImage: "doc.badge.plus")
                    }
                    if let importMessage {
                        Text(importMessage).font(.caption).foregroundStyle(.secondary)
                    }

                    step(
                        number: 3,
                        title: "LocalDevVPN is connected",
                        detail: "Free App Store app. It only loops back to your own iPhone — your internet traffic isn't sent anywhere. Turn it on before teleporting.",
                        done: tunnel.isConnected
                    )
                    Button {
                        connectLocalDevVPN()
                    } label: {
                        Label("Turn on VPN (or get it from App Store)", systemImage: "network")
                    }
                    Button {
                        startTunnelInBackground()
                    } label: {
                        Label("Reconnect", systemImage: "arrow.clockwise")
                    }

                    step(
                        number: 4,
                        title: "Developer image ready",
                        detail: mounting.mountingThread != nil
                            ? "Setting up… keep the app open."
                            : "Downloads and loads automatically once steps 2 and 3 are done.",
                        done: mounting.coolisMounted
                    )
                } header: {
                    Text("One-time setup")
                } footer: {
                    Text("When steps 2–4 show a green check, go to the Map tab and teleport. No computer or cable needed after this.")
                }

                Section {
                    Picker("Turn off automatically after", selection: $engine.killswitchMinutes) {
                        ForEach(killswitchChoices, id: \.self) { minutes in
                            Text(label(for: minutes)).tag(minutes)
                        }
                    }
                } header: {
                    Text("Safety")
                } footer: {
                    Text("Killswitch: your real location comes back on its own after this long.")
                }

                Section("Advanced") {
                    Button("All engine settings") { showAdvanced = true }
                }
            }
            .id(refresh)
            .navigationTitle("Setup")
            .sheet(isPresented: $showAdvanced) { SettingsView() }
            .onAppear {
                MountingProgress.shared.checkforMounted()
                refresh = UUID()
            }
            .onChange(of: tunnel.isConnected) { _, connected in
                if connected { MountingProgress.shared.pubMount() }
            }
            .fileImporter(
                isPresented: $showPicker,
                allowedContentTypes: PairingFileStore.supportedContentTypes,
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    do {
                        try PairingFileStore.importFromPicker(url)
                        importMessage = "Pairing file imported."
                        startTunnelInBackground()
                        refresh = UUID()
                    } catch {
                        importMessage = "Import failed: \(error.localizedDescription)"
                    }
                case .failure(let error):
                    importMessage = "Import failed: \(error.localizedDescription)"
                }
            }
        }
    }

    private func label(for minutes: Int) -> String {
        switch minutes {
        case 0: return "Never"
        case 60: return "1 hour"
        case let m where m > 60: return "\(m / 60) hours"
        default: return "\(minutes) min"
        }
    }

    private func step(number: Int, title: String, detail: String, done: Bool?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(done == true ? Color.green : Color.secondary.opacity(0.2))
                    .frame(width: 28, height: 28)
                if done == true {
                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                } else {
                    Text("\(number)").font(.caption.bold())
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
