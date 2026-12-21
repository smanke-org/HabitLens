import CloudKit
import Foundation

/// Reads every Mac's published counts from the shared CloudKit container.
actor HabitCloud {
    static let shared = HabitCloud()

    /// CloudKit traps if the container isn't in the entitlements, so nothing here runs until
    /// HLCloudKitEnabled is turned on in Info.plist (after the container is registered).
    nonisolated static var isEnabled: Bool {
        Bundle.main.object(forInfoDictionaryKey: "HLCloudKitEnabled") as? Bool ?? false
    }

    private lazy var database = CKContainer(identifier: HabitRecord.containerID).privateCloudDatabase

    /// All published records. There are only a handful (apps × Macs), so this always reads
    /// the whole zone rather than keeping change tokens.
    func fetchAll() async throws -> [DeviceCounts] {
        var out: [DeviceCounts] = []
        var token: CKServerChangeToken?
        var more = true
        do {
            while more {
                let changes = try await database.recordZoneChanges(inZoneWith: HabitRecord.zoneID, since: token)
                for (_, result) in changes.modificationResultsByID {
                    guard case .success(let mod) = result,
                          let fields = HabitRecord.read(mod.record) else { continue }
                    if fields.app == ChartCardStore.cloudApp {
                        if let json = fields.appName { ChartCardStore.applyFromCloud(Data(json.utf8), updated: fields.updated) }
                        continue
                    }
                    guard
                          case let app = HabitApp(rawValue: fields.app),
                          HabitApp.known.contains(app) || (app.isNamed && fields.appName != nil) else { continue }
                    if let name = fields.appName { TimeInFront.register(app.rawValue, name: name) }
                    out.append(DeviceCounts(app: app, appName: fields.appName, deviceID: fields.deviceID, deviceName: fields.deviceName,
                                            updated: fields.updated, days: fields.days))
                }
                token = changes.changeToken
                more = changes.moreComing
            }
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            return [] // no Mac has published yet
        }
        return out
    }

    /// Saves the chart cards for the other devices. They travel in a DailyCounts record (with
    /// the cards' JSON in its encrypted appName field), which the production schema already
    /// has; the counts readers skip it because "settings.charts" isn't an app.
    func saveChartCards(_ data: Data) async {
        guard let json = String(data: data, encoding: .utf8) else { return }
        let id = CKRecord.ID(recordName: "settings_charts", zoneID: HabitRecord.zoneID)
        do {
            let record = (try? await database.record(for: id)) ?? CKRecord(recordType: HabitRecord.recordType, recordID: id)
            try HabitRecord.fill(record, app: ChartCardStore.cloudApp, deviceID: "settings", deviceName: "settings", days: [:], appName: json)
            _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
        } catch let error as CKError where error.code == .zoneNotFound {
            _ = try? await database.modifyRecordZones(saving: [CKRecordZone(zoneID: HabitRecord.zoneID)], deleting: [])
        } catch {}
    }

    /// A silent push whenever any Mac publishes, so the widget updates within minutes.
    func subscribeIfNeeded() async throws {
        let key = "habitCloud.subscribed"
        guard !HabitStore.defaults.bool(forKey: key) else { return }
        let subscription = CKDatabaseSubscription(subscriptionID: "habits-changes")
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        subscription.notificationInfo = info
        _ = try await database.save(subscription)
        HabitStore.defaults.set(true, forKey: key)
    }
}

