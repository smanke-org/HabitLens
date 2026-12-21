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

    /// A settings record's text (encrypted appName) and when it was saved, or nil if there is
    /// none. Like the chart cards, settings travel in DailyCounts records whose app isn't an app.
    func fetchSettingsRecord(_ recordName: String) async throws -> (text: String, updated: Date)? {
        let id = CKRecord.ID(recordName: recordName, zoneID: HabitRecord.zoneID)
        do {
            let record = try await database.record(for: id)
            guard let fields = HabitRecord.read(record), let text = fields.appName else { return nil }
            return (text, fields.updated)
        } catch let error as CKError where [.unknownItem, .zoneNotFound, .userDeletedZone].contains(error.code) {
            return nil
        }
    }

    /// Saves a settings record, creating the zone first if no device has published yet.
    func saveSettingsRecord(_ recordName: String, app: String, text: String) async throws {
        let id = CKRecord.ID(recordName: recordName, zoneID: HabitRecord.zoneID)
        func save() async throws {
            let record = (try? await database.record(for: id)) ?? CKRecord(recordType: HabitRecord.recordType, recordID: id)
            try HabitRecord.fill(record, app: app, deviceID: "settings", deviceName: "settings", days: [:], appName: text)
            _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
        }
        do {
            try await save()
        } catch let error as CKError where error.code == .zoneNotFound {
            _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: HabitRecord.zoneID)], deleting: [])
            try await save()
        }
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

