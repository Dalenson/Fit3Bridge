import Foundation
import HealthKit
import Combine
import Fit3Kit

/// Health data stays on this device. Export to Apple Health is opt-in.
@MainActor
final class HealthBridge: ObservableObject {
    static let shared = HealthBridge()

    @Published private(set) var latest: [Int: HealthCodec.Sample] = [:]
    @Published private(set) var hasStepsToday = false
    @Published private(set) var todaySteps = 0
    @Published private(set) var todayCalories = 0.0
    @Published private(set) var message = ""
    @Published private(set) var enabled: Bool

    private let store = HKHealthStore()
    private let defaults = UserDefaults.standard
    private var stepBins: [Date: HealthCodec.StepInterval] = [:]
    private init() { enabled = defaults.bool(forKey: "health.exportEnabled") }

    func enable() {
        guard HKHealthStore.isHealthDataAvailable() else {
            message = "Apple Saúde indisponível neste aparelho"
            return
        }
        let types: Set<HKSampleType> = [
            HKObjectType.quantityType(forIdentifier: .heartRate)!,
            HKObjectType.quantityType(forIdentifier: .oxygenSaturation)!,
            HKObjectType.quantityType(forIdentifier: .stepCount)!,
            HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)!,
            HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning)!,
            HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!,
        ]
        store.requestAuthorization(toShare: types, read: []) { [weak self] ok, error in
            Task { @MainActor in
                guard let self else { return }
                self.enabled = ok
                self.defaults.set(ok, forKey: "health.exportEnabled")
                let reason = error?.localizedDescription ?? "Permissão do Apple Saúde não concedida"
                self.message = ok ? "Exportação ativada" :
                    (reason.contains("com.apple.developer.healthkit")
                     ? "A assinatura do AltStore não incluiu acesso ao Apple Saúde. Os dados podem aparecer aqui no Fit3Bridge."
                     : reason)
            }
        }
    }

    func disable() {
        enabled = false
        defaults.set(false, forKey: "health.exportEnabled")
        message = "Exportação pausada"
    }

    func receive(_ samples: [HealthCodec.Sample]) {
        for sample in samples {
            if let previous = latest[sample.kind.rawValue], previous.end > sample.end { continue }
            latest[sample.kind.rawValue] = sample
            if enabled { save(sample) }
        }
    }

    func receive(_ intervals: [HealthCodec.StepInterval]) {
        let today = Calendar.current.startOfDay(for: Date())
        stepBins = stepBins.filter { $0.key >= today }
        for interval in intervals {
            let minute = Date(timeIntervalSince1970: floor(interval.start.timeIntervalSince1970 / 60) * 60)
            if minute < today {
                if enabled { save(interval) }
                continue
            }
            if let old = stepBins[minute], old.steps > interval.steps { continue }
            if stepBins[minute] == interval { continue }
            stepBins[minute] = interval
            if enabled { save(interval) }
        }
        hasStepsToday = !stepBins.isEmpty
        todaySteps = stepBins.values.reduce(0) { $0 + $1.steps }
        todayCalories = stepBins.values.reduce(0) { $0 + $1.calories }
    }

    private func save(_ interval: HealthCodec.StepInterval) {
        let end = interval.start.addingTimeInterval(60)
        let key = "\(Int(interval.start.timeIntervalSince1970))"
        let measures: [(HKQuantityTypeIdentifier, HKUnit, Double, String)] = [
            (.stepCount, .count(), Double(interval.steps), "steps"),
            (.activeEnergyBurned, .kilocalorie(), interval.calories, "calories"),
            (.distanceWalkingRunning, .meter(), interval.distanceMeters, "distance"),
        ]
        for (type, unit, value, name) in measures where value > 0 {
            let object = HKQuantitySample(type: HKObjectType.quantityType(forIdentifier: type)!,
                                          quantity: HKQuantity(unit: unit, doubleValue: value),
                                          start: interval.start, end: end,
                                          metadata: metadata("\(name)-\(key)", version: interval.steps + 1))
            store.save(object) { [weak self] ok, error in
                if !ok {
                    Task { @MainActor in self?.message = error?.localizedDescription ?? "Falha ao salvar passos no Apple Saúde" }
                }
            }
        }
    }

    private func save(_ sample: HealthCodec.Sample) {
        let identifier: String
        let object: HKSample
        switch sample.kind {
        case .heartRate:
            guard let value = sample.value else { return }
            identifier = "heart-\(Int(sample.end.timeIntervalSince1970))"
            object = HKQuantitySample(type: HKObjectType.quantityType(forIdentifier: .heartRate)!,
                                      quantity: HKQuantity(unit: HKUnit.count().unitDivided(by: .minute()),
                                                           doubleValue: Double(value)),
                                      start: sample.start, end: sample.end,
                                      metadata: metadata(identifier))
        case .oxygen:
            guard let value = sample.value else { return }
            identifier = "oxygen-\(Int(sample.end.timeIntervalSince1970))"
            object = HKQuantitySample(type: HKObjectType.quantityType(forIdentifier: .oxygenSaturation)!,
                                      quantity: HKQuantity(unit: .percent(), doubleValue: Double(value) / 100),
                                      start: sample.start, end: sample.end,
                                      metadata: metadata(identifier))
        case .sleep:
            guard sample.end > sample.start else { return }
            identifier = "sleep-\(Int(sample.start.timeIntervalSince1970))-\(Int(sample.end.timeIntervalSince1970))"
            object = HKCategorySample(type: HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!,
                                      value: HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
                                      start: sample.start, end: sample.end,
                                      metadata: metadata(identifier))
        case .stress:
            return // Apple Health has no direct stress score sample type.
        }
        store.save(object) { [weak self] ok, error in
            if !ok {
                Task { @MainActor in self?.message = error?.localizedDescription ?? "Falha ao salvar no Apple Saúde" }
            }
        }
    }

    private func metadata(_ identifier: String, version: Int = 1) -> [String: Any] {
        [HKMetadataKeySyncIdentifier: "fit3bridge-\(identifier)", HKMetadataKeySyncVersion: version]
    }
}
