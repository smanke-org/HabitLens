import Foundation
import SwiftUI
import WidgetKit

@Observable
@MainActor
final class AppModel {
    var snapshot: HabitSnapshot = HabitStore.load()
    var app: HabitApp?
    var deviceID: String?
    var selected: Date?
    var factors: [HabitApp: Double] = HabitStore.factors()
    var status: String = ""
    var isRefreshing = false

    var days: HabitDays { snapshot.days(app: app, deviceID: deviceID) }

    func widgetData(_ date: Date = .now) -> WidgetData {
        WidgetData(snapshot: snapshot, app: app, deviceID: deviceID, factors: factors, date: date)
    }

    /// Reads the factors again, after HabitLens for Mac's settings sync adopted another Mac's.
    func reloadFactors() {
        factors = HabitStore.factors()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func setFactor(_ seconds: Double, for app: HabitApp) {
        factors[app] = seconds
        HabitStore.setFactor(seconds, for: app)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Fetch the Macs' counts from CloudKit when it's set up; otherwise keep sample data.
    func refresh() async {
        guard HabitCloud.isEnabled else {
            status = "Showing sample data. iCloud sync turns on once the CloudKit container is set up."
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let devices = try await HabitCloud.shared.fetchAll() + HabitStore.localDevices()
            let snap = HabitSnapshot(devices: devices, fetched: .now, isSample: devices.isEmpty)
            snapshot = devices.isEmpty ? SampleData.snapshot() : snap
            if devices.isEmpty {
                HabitStore.clear()
                status = "No Mac has published counts yet. Showing sample data."
            } else {
                HabitStore.save(snap)
                status = "Updated \(Date.now.formatted(date: .omitted, time: .shortened)) from \(snap.macs.count) device\(snap.macs.count == 1 ? "" : "s")."
            }
            WidgetCenter.shared.reloadAllTimelines()
            try? await HabitCloud.shared.subscribeIfNeeded()
        } catch {
            status = "Couldn't reach iCloud: \(error.localizedDescription)"
        }
    }
}
