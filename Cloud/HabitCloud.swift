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
                          let fields = HabitRecord.read(mod.record),
                          case let app = HabitApp(rawValue: fields.app),
                          HabitApp.known.contains(app) || (app.isTimeInFront && fields.appName != nil) else { continue }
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

