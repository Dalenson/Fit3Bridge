import SwiftUI
import Fit3Kit

struct ContentView: View {
    @EnvironmentObject var band: BandManager
    @State private var showingScanner = false
    @State private var callsEnabled = CallMonitor.shared.enabled
    @State private var missedCalls = CallMonitor.shared.notifyMissed
    @State private var keepAlive = KeepAlive.shared.enabled
    @ObservedObject private var health = HealthBridge.shared
    @AppStorage("alerts.messages") private var messagesLevel = AlertLevel.alert.rawValue
    @AppStorage("alerts.mail") private var mailLevel = AlertLevel.alert.rawValue
    @AppStorage("alerts.other") private var otherLevel = AlertLevel.alert.rawValue

    var body: some View {
        NavigationStack {
            List {
                statusSection
                if band.hasSavedBand { actionsSection }
                healthSection
                alertsSection
                notificationSection
                Section("Help & debugging") {
                    NavigationLink("Configurar avisos automáticos (Atalhos)") { ShortcutsHelpView() }
                    NavigationLink("Protocol log") { LogView() }
                }
            }
            .navigationTitle("Fit3 Bridge")
            .sheet(isPresented: $showingScanner) { ScannerView() }
        }
    }

    private var statusSection: some View {
        Section {
            HStack(spacing: 14) {
                Image(systemName: "applewatch.side.right")
                    .font(.system(size: 36))
                    .foregroundStyle(band.isReady ? .green : .secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(band.bandName ?? "No band").font(.headline)
                    Text(band.phase.rawValue).font(.subheadline).foregroundStyle(.secondary)
                    if let v = band.softwareVersion {
                        Text("Firmware \(v)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let b = band.battery {
                    Label("\(b.percent)%", systemImage: b.charging ? "battery.100.bolt" : batteryIcon(b.percent))
                        .font(.subheadline.monospacedDigit())
                }
            }
            .padding(.vertical, 4)
            if !band.lastResult.isEmpty {
                Text(band.lastResult).font(.footnote).foregroundStyle(.secondary)
            }
            Button(band.hasSavedBand ? "Choose a different band" : "Find my Galaxy Fit3") {
                showingScanner = true
            }
        }
    }

    private var actionsSection: some View {
        Section("Band") {
            Button("Send test notification") { band.sendTestNotification() }
                .disabled(!band.isReady)
            Button("Test call alert (rings 10 s)") { band.sendTestCall() }
                .disabled(!band.isReady)
            NavigationLink("Mostradores do relógio") { WatchFacesView() }
                .disabled(!band.isReady)
            Button("Sync time") { band.syncTime() }
                .disabled(!band.isReady)
            Button("Refresh battery") { band.requestBattery() }
                .disabled(!band.isReady)
            Button("Reconnect") { band.reconnect() }
            Button("Forget band", role: .destructive) { band.forgetBand() }
        }
    }

    private var alertsSection: some View {
        Section {
            Toggle("Incoming call alerts", isOn: $callsEnabled)
                .onChange(of: callsEnabled) { _, v in CallMonitor.shared.enabled = v }
            Toggle("Missed call alerts", isOn: $missedCalls)
                .onChange(of: missedCalls) { _, v in CallMonitor.shared.notifyMissed = v }
                .disabled(!callsEnabled)
            Toggle("Keep running in background", isOn: $keepAlive)
                .onChange(of: keepAlive) { _, v in KeepAlive.shared.enabled = v }
        } header: {
            Text("Calls")
        } footer: {
            Text("iOS pauses apps in the background, so call alerts only work reliably with "
                 + "\"Keep running in background\" on. It plays inaudible silence and uses a little extra battery. "
                 + "iOS does not let apps see the caller's name.")
        }
    }

    private var healthSection: some View {
        Section {
            Button("Importar da Fit3 para este iPad") { band.requestHealthSnapshot() }
                .disabled(!band.isReady)
            Text(band.healthStatus).font(.footnote).foregroundStyle(.secondary)
            Text(band.healthTrace).font(.caption).textSelection(.enabled)
            if !band.syncSummary.isEmpty {
                Text(band.syncSummary).font(.caption.monospacedDigit()).textSelection(.enabled)
                ShareLink(item: band.syncSummary) { Label("Compartilhar resumo técnico", systemImage: "square.and.arrow.up") }
            }
            if health.hasStepsToday {
                LabeledContent("Passos hoje", value: "\(health.todaySteps) (parcial)")
            LabeledContent("Calorias ativas", value: String(format: "%.0f kcal (parcial)", health.todayCalories))
            } else {
                Text("Ainda sem registros de passos e calorias de hoje.")
            }
            metric("Frequência cardíaca", kind: .heartRate, suffix: "bpm")
            metric("Oxigênio", kind: .oxygen, suffix: "%")
            metric("Estresse", kind: .stress, suffix: "/100")
            if let sample = health.latest[HealthCodec.Sample.Kind.sleep.rawValue] {
                LabeledContent("Sono", value: "\(Int(sample.end.timeIntervalSince(sample.start) / 60)) min")
            } else {
                LabeledContent("Sono", value: "Aguardando dados")
            }
            DisclosureGroup("Exportar para Apple Saúde (opcional)") {
                Text("Requer assinatura com HealthKit. Se o AltStore remover essa permissão, use a importação local acima.").font(.footnote)
            if health.enabled {
                Button("Pausar exportação para Apple Saúde") { health.disable() }
            } else {
                Button("Ativar exportação para Apple Saúde") { health.enable() }
            }
            if !health.message.isEmpty { Text(health.message).font(.footnote).foregroundStyle(.secondary) }
            }
        } header: {
            Text("Saúde · teste 0.2.2")
        } footer: {
            Text("As medições chegam quando o Fit3 envia uma sincronização. Os passos e calorias "
                 + "mostrados podem ser parciais. A exportação é opcional; passos, calorias, "
                 + "frequência cardíaca, oxigênio e sono são enviados ao Apple Saúde. "
                 + "O índice de estresse aparece apenas aqui.")
        }
    }

    private func metric(_ title: String, kind: HealthCodec.Sample.Kind, suffix: String) -> some View {
        let sample = health.latest[kind.rawValue]
        return LabeledContent(title, value: sample?.value.map { "\($0)\(suffix)" } ?? "Aguardando dados")
    }

    private var notificationSection: some View {
        Section {
            alertPicker("SMS / iMessage", selection: $messagesLevel)
            alertPicker("E-mail", selection: $mailLevel)
            alertPicker("Outros apps", selection: $otherLevel)
        } header: {
            Text("Prioridade dos avisos")
        } footer: {
            Text("Alertar mostra o aviso no relógio; Silencioso envia sem alerta; Desligado ignora. "
                 + "Configure no app Atalhos quais notificações chegam ao Fit3Bridge.")
        }
    }

    private func alertPicker(_ title: String, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(AlertLevel.allCases) { level in
                Text(level.label).tag(level.rawValue)
            }
        }
    }

    private func batteryIcon(_ p: Int) -> String {
        switch p {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }
}

struct ScannerView: View {
    @EnvironmentObject var band: BandManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if band.discovered.isEmpty {
                        HStack {
                            ProgressView()
                            Text("Looking for your band…").foregroundStyle(.secondary)
                        }
                    }
                    ForEach(band.discovered) { device in
                        Button {
                            band.choose(device)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(device.name)
                                    Text(device.alreadyConnected ? "Connected to iPhone" : "Signal \(device.rssi) dBm")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                        }
                    }
                } footer: {
                    Text("Before connecting: in iPhone Settings → Bluetooth, tap ⓘ next to the band and "
                         + "choose \"Forget This Device\". Then reset the band (on the band: Settings → General → Reset) "
                         + "so it shows the pairing screen. If iOS asks to pair, accept.")
                }
                Section {
                    Toggle("Show all Bluetooth devices", isOn: $band.showAllDevices)
                        .onChange(of: band.showAllDevices) { _, _ in band.startScan() }
                }
            }
            .navigationTitle("Find band")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Rescan") { band.startScan() } }
            }
            .onAppear { band.startScan() }
            .onDisappear { band.stopScan() }
        }
    }
}

struct WatchFacesView: View {
    @EnvironmentObject var band: BandManager

    var body: some View {
        List {
            Section {
                if band.facesLoading && band.faces.isEmpty {
                    HStack { ProgressView(); Text("Carregando…").foregroundStyle(.secondary) }
                } else if band.faces.isEmpty {
                    Text("Nenhum mostrador recebido. Toque em Atualizar para tentar novamente.")
                        .foregroundStyle(.secondary)
                }
                ForEach(band.faces) { face in
                    Button {
                        band.selectWatchFace(face)
                    } label: {
                        HStack {
                            Image(systemName: face.current ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(face.current ? .green : .secondary)
                            VStack(alignment: .leading) {
                                Text(face.label)
                                if face.current { Text("Em uso").font(.caption).foregroundStyle(.green) }
                            }
                            Spacer()
                            Text("estilo \(face.sampler)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(!face.selectable)
                }
            } header: {
                Text("Instalados no Fit3")
            } footer: {
                Text("Toque em um mostrador para usá-lo. Novos mostradores exigem uma transferência "
                     + "Bluetooth Classic que ainda não está disponível neste app para iPhone.")
            }
            if !band.lastResult.isEmpty {
                Text(band.lastResult).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Mostradores")
        .toolbar { Button("Atualizar") { band.loadWatchFaces() } }
        .refreshable { band.loadWatchFaces() }
        .onAppear { band.loadWatchFaces() }
    }
}

struct LogView: View {
    @EnvironmentObject var log: Logbook

    var body: some View {
        List(log.lines.reversed()) { line in
            VStack(alignment: .leading, spacing: 2) {
                Text(log.format(line)).font(.caption2).foregroundStyle(.secondary)
                Text(line.text).font(.caption.monospaced()).textSelection(.enabled)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Protocol log")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                ShareLink(item: log.fileURL) { Image(systemName: "square.and.arrow.up") }
                Button("Clear") { log.clear() }
            }
        }
    }
}

struct ShortcutsHelpView: View {
    var body: some View {
        List {
            Section("iOS 27 ou mais recente: qualquer app escolhido") {
                step(1, "No app Atalhos, crie um atalho com a ação ‘Send to Galaxy Fit3’.")
                step(2, "No atalho, configure uma automação do tipo Notificação e escolha o app, por exemplo Gmail.")
                step(3, "Use o título e o texto da Notificação como Title e Message. Em App, escolha Mail para e-mail, Messages para mensagens ou Other para os demais.")
                step(4, "Em Source App, escreva o nome que deve aparecer no relógio. Ative a execução automática, sem pedir confirmação.")
            }
            Section("iOS 18–26: SMS / iMessage") {
                step(1, "Atalhos → Automação → + → Mensagem.")
                step(2, "Configure para executar imediatamente. Crie uma automação em branco e adicione ‘Send to Galaxy Fit3’.")
                step(3, "Em Title, use Remetente da Entrada do Atalho; em Message, use Conteúdo. Em App, escolha Messages.")
            }
            Section("Teste") {
                Text("Receba uma notificação real do app escolhido. Se não aparecer no relógio, "
                     + "confira a prioridade nesta tela e o Registro do protocolo.")
                    .font(.callout)
            }
        }
        .navigationTitle("Shortcuts setup")
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(.headline).frame(width: 22)
            Text(text).font(.callout)
        }
    }
}

