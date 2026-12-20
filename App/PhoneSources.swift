import CloudKit
import CryptoKit
import EventKit
import Foundation
import HealthKit
import Photos
import UIKit

/// Counts HabitLens takes from the iPhone itself: Health steps, Calendar events, photos taken,
/// reminders completed, and anything logged with the "Log to HabitLens" Shortcuts action.
///
/// Each is published like a Mac app's counts, with the iPhone as the "device", so the widgets
/// and the Mac show them too. Steps are the exception: Apple doesn't allow health data in
/// iCloud, so they're kept in the App Group and shown on this iPhone only. Only numbers per day leave the phone: never what a photo
/// shows, what an event is called or which reminder it was.
@Observable
@MainActor
final class PhoneSources {
    static let shared = PhoneSources()

    struct Status: Equatable {
        var today = 0
        var days = 0
        var error: String?
    }

    private(set) var status: [HabitApp: Status] = [:]
    private let defaults = HabitStore.defaults
    private var lastSent: [HabitApp: [String: Int]] = [:]
    private var zoneReady = false

    static let sources: [HabitApp] = [.steps, .calendar, .photos, .reminders]

    // MARK: On and off

    func isOn(_ app: HabitApp) -> Bool { defaults.bool(forKey: "phone.\(app.rawValue)") }

    /// Asks iOS for access, then turns the source on and counts it.
    func turnOn(_ app: HabitApp) async {
        do {
            try await requestAccess(app)
            defaults.set(true, forKey: "phone.\(app.rawValue)")
            await refresh(only: app)
        } catch {
            status[app] = Status(error: error.localizedDescription)
        }
    }

    func turnOff(_ app: HabitApp) {
        defaults.set(false, forKey: "phone.\(app.rawValue)")
        status[app] = nil
        lastSent[app] = nil
        if app.staysOnDevice { HabitStore.removeLocal(app) } else { delete(app) }
    }

    struct AccessError: LocalizedError {
        var errorDescription: String?
        init(_ s: String) { errorDescription = s }
    }

    private let health = HKHealthStore()
    private let events = EKEventStore()

    private func requestAccess(_ app: HabitApp) async throws {
        switch app {
        case .steps:
            guard HKHealthStore.isHealthDataAvailable() else { throw AccessError("Health isn't available on this device.") }
            try await health.requestAuthorization(toShare: [], read: [HKQuantityType(.stepCount)])
        case .calendar:
            guard try await events.requestFullAccessToEvents() else {
                throw AccessError("HabitLens can't see your calendars. Allow it in Settings › Privacy & Security › Calendars.")
            }
        case .reminders:
            guard try await events.requestFullAccessToReminders() else {
                throw AccessError("HabitLens can't see your reminders. Allow it in Settings › Privacy & Security › Reminders.")
            }
        case .photos:
            let s = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            guard s == .authorized || s == .limited else {
                throw AccessError("HabitLens can't count your photos. Allow it in Settings › Privacy & Security › Photos.")
            }
        default: break
        }
    }

    // MARK: Counting

    /// Recounts every source that's on and every logged habit, and publishes what changed.
    func refresh(only: HabitApp? = nil) async {
        let start = Calendar.current.date(byAdding: .day, value: -HabitRecord.daysKept, to: Calendar.current.startOfDay(for: .now))!
        for app in Self.sources where isOn(app) && (only == nil || only == app) {
            do {
                let days = try await count(app, since: start)
                status[app] = Status(today: days[DayKey.key(.now)] ?? 0, days: days.count)
                await publish(app, days: days)
            } catch {
                status[app] = Status(error: error.localizedDescription)
            }
        }
        if only == nil { await publishLogs() }
    }

    private func count(_ app: HabitApp, since start: Date) async throws -> [String: Int] {
        switch app {
        case .steps: return try await steps(since: start)
        case .calendar: return calendarEvents(since: start)
        case .reminders: return await remindersCompleted(since: start)
        case .photos: return photosTaken(since: start)
        default: return [:]
        }
    }

    /// Steps per day from Health, de-duplicated across iPhone and Watch by HealthKit itself.
    private func steps(since start: Date) async throws -> [String: Int] {
        let type = HKQuantityType(.stepCount)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: .now)
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
        let collection = try await query.result(for: health)
        var out: [String: Int] = [:]
        collection.enumerateStatistics(from: start, to: .now) { stats, _ in
            let n = Int(stats.sumQuantity()?.doubleValue(for: .count()) ?? 0)
            if n > 0 { out[DayKey.key(stats.startDate)] = n }
        }
        return out
    }

    /// Timed events per day (all-day events like birthdays and holidays don't count).
    private func calendarEvents(since start: Date) -> [String: Int] {
        var out: [String: Int] = [:]
        // EventKit searches at most four years at a time; a year and a bit fits in one.
        let predicate = events.predicateForEvents(withStart: start, end: .now, calendars: nil)
        var seen = Set<String>()
        for event in events.events(matching: predicate) where !event.isAllDay {
            // A recurring event's occurrences share an identifier; key by start too.
            let id = "\(event.eventIdentifier ?? ""):\(event.startDate.timeIntervalSince1970)"
            guard seen.insert(id).inserted else { continue }
            out[DayKey.key(event.startDate), default: 0] += 1
        }
        return out
    }

    /// Reminders completed per day.
    private func remindersCompleted(since start: Date) async -> [String: Int] {
        let predicate = events.predicateForCompletedReminders(withCompletionDateStarting: start, ending: .now, calendars: nil)
        let dates: [Date] = await withCheckedContinuation { cont in
            events.fetchReminders(matching: predicate) { reminders in
                cont.resume(returning: (reminders ?? []).compactMap(\.completionDate))
            }
        }
        var out: [String: Int] = [:]
        for d in dates { out[DayKey.key(d), default: 0] += 1 }
        return out
    }

    /// Photos and videos taken per day, not counting screenshots or saved images.
    private func photosTaken(since start: Date) -> [String: Int] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND (mediaType == %d OR mediaType == %d)",
                                        start as NSDate, PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        options.includeAssetSourceTypes = [.typeUserLibrary]
        var out: [String: Int] = [:]
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
            guard let date = asset.creationDate, !asset.mediaSubtypes.contains(.photoScreenshot) else { return }
            out[DayKey.key(date), default: 0] += 1
        }
        return out
    }

    // MARK: Logged habits (the Shortcuts action)

    /// habit name → "yyyy-MM-dd" → count. In the App Group, so the action can write it.
    static func logs() -> [String: [String: Int]] {
        HabitStore.defaults.dictionary(forKey: "phone.logs") as? [String: [String: Int]] ?? [:]
    }

    /// Adds `amount` to today's count for `habit`, returns the new count.
    @discardableResult
    static func log(_ habit: String, amount: Int = 1, on date: Date = .now) -> Int {
        let name = habit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return 0 }
        var all = logs()
        // Match an existing habit regardless of case, so "Water" and "water" are one.
        let key = all.keys.first { $0.caseInsensitiveCompare(name) == .orderedSame } ?? name
        all[key, default: [:]][DayKey.key(date), default: 0] += amount
        HabitStore.defaults.set(all, forKey: "phone.logs")
        TimeInFront.register(Self.logKey(key), name: key)
        return all[key]?[DayKey.key(date)] ?? 0
    }

    static func removeLog(_ habit: String) {
        var all = logs()
        all[habit] = nil
        HabitStore.defaults.set(all, forKey: "phone.logs")
        Task { @MainActor in shared.delete(HabitApp(rawValue: logKey(habit))) }
    }

    /// "log_" plus a hash of the name, so iCloud's one unencrypted field never names it.
    nonisolated static func logKey(_ habit: String) -> String {
        let digest = SHA256.hash(data: Data("HabitLens.log:\(habit.lowercased())".utf8))
        return HabitApp.loggedPrefix + digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private func publishLogs() async {
        for (habit, days) in Self.logs() {
            let app = HabitApp(rawValue: Self.logKey(habit))
            TimeInFront.register(app.rawValue, name: habit)
            await publish(app, days: days, appName: habit)
        }
    }

    // MARK: Publishing (the iPhone is one more device)

    private var database: CKDatabase { CKContainer(identifier: HabitRecord.containerID).privateCloudDatabase }

    private func publish(_ app: HabitApp, days all: [String: Int], appName: String? = nil) async {
        if app.staysOnDevice {
            HabitStore.saveLocal(DeviceCounts(app: app, deviceID: Self.deviceID, deviceName: Self.deviceName,
                                              updated: .now, days: HabitRecord.trimmed(all)))
            // Earlier versions sent steps to iCloud: take that record down once.
            if !defaults.bool(forKey: "phone.removedCloud.\(app.rawValue)") {
                delete(app)
                defaults.set(true, forKey: "phone.removedCloud.\(app.rawValue)")
            }
            return
        }
        guard HabitCloud.isEnabled else { return }
        let days = HabitRecord.trimmed(all)
        guard days != lastSent[app] else { return }
        let record = CKRecord(recordType: HabitRecord.recordType, recordID: HabitRecord.recordID(app: app.rawValue, deviceID: Self.deviceID))
        do {
            try HabitRecord.fill(record, app: app.rawValue, deviceID: Self.deviceID, deviceName: Self.deviceName, days: days, appName: appName)
            if !zoneReady {
                _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: HabitRecord.zoneID)], deleting: [])
                zoneReady = true
            }
            _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            lastSent[app] = days
        } catch {
            zoneReady = false
            if Self.sources.contains(app) { status[app]?.error = "Couldn't send to iCloud: \(error.localizedDescription)" }
        }
    }

    private func delete(_ app: HabitApp) {
        guard HabitCloud.isEnabled else { return }
        Task { _ = try? await database.modifyRecords(saving: [], deleting: [HabitRecord.recordID(app: app.rawValue, deviceID: Self.deviceID)]) }
    }

    /// A stable ID for this iPhone, kept in the App Group (identifierForVendor can change on
    /// reinstall, which would leave an orphan device behind).
    static var deviceID: String {
        let key = "phone.deviceID"
        if let id = HabitStore.defaults.string(forKey: key) { return id }
        let id = "iphone-" + UUID().uuidString.prefix(8).lowercased()
        HabitStore.defaults.set(id, forKey: key)
        return id
    }

    /// iOS gives apps only the model name ("iPhone"), not the name the person chose.
    static var deviceName: String { UIDevice.current.model }
}
