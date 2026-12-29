#if os(iOS)
import CloudKit
import Combine
import StrandAnalytics
import UIKit

/// The friend's latest shared days, as last fetched. Cached so the card draws without the network.
struct DuoFriend: Codable, Equatable {
    var name: String
    var days: [DuoDay]
    var updated: Date?
}

/// Duo: the one place in the app that talks to CloudKit.
///
/// Each person owns a zone called `Duo` in their private database and shares that whole zone read-only
/// with the other. Stopping therefore means deleting your own zone, which removes your data from iCloud
/// whatever the friend does. Scores are written to `encryptedValues`.
///
/// Every operation runs through `enqueue`, one at a time, so a publish can never land after a stop.
@MainActor
final class DuoController: ObservableObject {
    static let shared = DuoController()

    private static let zoneName = "Duo"
    private static let recordType = "DuoDay"
    private static let sharingKey = "duo.sharing"
    private static let friendKey = "duo.friend"
    nonisolated static let nameKey = "duo.name"

    /// Whether my own zone exists, i.e. my scores are in iCloud. The server is the truth.
    @Published private(set) var sharing = false
    @Published private(set) var friend: DuoFriend?
    @Published private(set) var mine: [DuoDay] = []
    @Published private(set) var busy = false
    @Published var errorMessage: String?

    /// Asks the shell to show the Duo tab.
    let openRequests = PassthroughSubject<Void, Never>()

    private weak var model: AppModel?
    private var subscriptions = Set<AnyCancellable>()
    private var tail: Task<Void, Never>?
    private var lastPublished: [DuoDay] = []
    private var lastPublishedName = ""

    /// nil when the build carries no container id. Built lazily: `CKContainer(identifier:)` traps in a
    /// build without the iCloud entitlement, so nothing touches it until Duo is actually used.
    private lazy var container: CKContainer? = {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "DuoContainerIdentifier") as? String,
              !id.isEmpty else { return nil }
        return CKContainer(identifier: id)
    }()

    private init() {
        sharing = UserDefaults.standard.bool(forKey: Self.sharingKey)
        friend = Self.loadFriend()
    }

    private var ownZoneID: CKRecordZone.ID { CKRecordZone.ID(zoneName: Self.zoneName) }

    private var inUse: Bool { sharing || friend != nil }

    /// Called once at launch. Does not touch CloudKit for someone who has never used Duo.
    func attach(to model: AppModel) {
        self.model = model
        model.repo.$refreshSeq.dropFirst()
            .debounce(for: .seconds(3), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshIfInUse() }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshIfInUse() }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: .CKAccountChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // Another iCloud account must not see the previous one's friend.
                guard let self, self.inUse else { return }
                self.setFriend(nil)
                self.setSharing(false)
                self.lastPublished = []
                self.refresh()
            }
            .store(in: &subscriptions)
    }

    private func refreshIfInUse() {
        if inUse { refresh() }
    }

    func refresh() {
        enqueue { try await $0.sync() }
    }

    // MARK: - Actions

    func startSharing() {
        enqueue { controller in
            let db = try await controller.database(\.privateCloudDatabase)
            let result = try await db.modifyRecordZones(saving: [CKRecordZone(zoneID: controller.ownZoneID)],
                                                        deleting: [])
            for zone in result.saveResults.values { _ = try zone.get() }
            controller.setSharing(true)
            controller.lastPublished = []
            try await controller.sync()
        }
    }

    /// Deletes my zone, and with it every record and the share. The flag only flips once iCloud agrees.
    func stopSharing() {
        enqueue { controller in
            let db = try await controller.database(\.privateCloudDatabase)
            let result = try await db.modifyRecordZones(saving: [], deleting: [controller.ownZoneID])
            for zone in result.deleteResults.values {
                do { try zone.get() } catch let error as CKError where error.code == .zoneNotFound {}
            }
            controller.setSharing(false)
            controller.lastPublished = []
        }
    }

    /// Leaves every Duo zone shared with me and forgets what was cached from it.
    func removeFriend() {
        enqueue { controller in
            let db = try await controller.database(\.sharedCloudDatabase)
            for zone in try await db.allRecordZones() where zone.zoneID.zoneName == Self.zoneName {
                // Deleting the share record from the shared database is how a participant leaves.
                _ = try await db.deleteRecord(withID: CKRecord.ID(recordName: CKRecordNameZoneWideShare,
                                                                  zoneID: zone.zoneID))
            }
            controller.setFriend(nil)
        }
    }

    /// The share for my zone, created on first use, for the system invite sheet. Invite-only: the link
    /// alone gives nobody access.
    func inviteShare() async -> (share: CKShare, container: CKContainer)? {
        var prepared: (share: CKShare, container: CKContainer)?
        await enqueue { controller in
            let db = try await controller.database(\.privateCloudDatabase)
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: controller.ownZoneID)
            var share: CKShare
            do {
                guard let existing = try await db.record(for: shareID) as? CKShare else { return }
                share = existing
            } catch let error as CKError where error.code == .unknownItem {
                share = CKShare(recordZoneID: controller.ownZoneID)
                share[CKShare.SystemFieldKey.title] = "Pulso Duo"
                share.publicPermission = .none
                let result = try await db.modifyRecords(saving: [share], deleting: [])
                for saved in result.saveResults.values {
                    if let saved = try saved.get() as? CKShare { share = saved }
                }
            }
            if let container = controller.container { prepared = (share, container) }
        }.value
        return prepared
    }

    /// Fallback for an invite link that does not open the app.
    func accept(link: String) {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https" else {
            errorMessage = String(localized: "That is not an invite link.")
            return
        }
        enqueue { controller in
            guard let container = controller.container else { throw DuoError.unavailable }
            try await controller.join(try await container.shareMetadata(for: url))
        }
    }

    func accept(_ metadata: CKShare.Metadata) {
        enqueue { try await $0.join(metadata) }
    }

    // MARK: - Sync

    private func join(_ metadata: CKShare.Metadata) async throws {
        guard let container, metadata.containerIdentifier == container.containerIdentifier else {
            throw DuoError.unavailable
        }
        // Opening your own invite link is a no-op, not an error.
        guard metadata.participantRole != .owner else { return }
        _ = try await container.accept(metadata)
        try await fetchFriend()
    }

    private func sync() async throws {
        // Local first, so my own column is filled even when iCloud can't be reached.
        await loadMine()
        let db = try await database(\.privateCloudDatabase)
        let zones = try await db.allRecordZones()
        setSharing(zones.contains { $0.zoneID.zoneName == Self.zoneName })
        if sharing { try await publish(to: db) }
        try await fetchFriend()
    }

    private func loadMine() async {
        guard let model else { return }
        let sleep = await model.repo.exploreSeries(key: "sleep_performance", source: "my-whoop")
        mine = DuoSummary.recent(days: model.repo.days,
                                 sleepScores: Dictionary(sleep.map { ($0.day, $0.value) },
                                                         uniquingKeysWith: { _, last in last }),
                                 today: Repository.logicalDayKey(Date()))
    }

    private func publish(to db: CKDatabase) async throws {
        let name = UserDefaults.standard.string(forKey: Self.nameKey) ?? ""
        guard !mine.isEmpty, mine != lastPublished || name != lastPublishedName else { return }
        let records = mine.map { day in
            let record = CKRecord(recordType: Self.recordType,
                                  recordID: CKRecord.ID(recordName: "day-\(day.day)", zoneID: ownZoneID))
            record["day"] = day.day
            record.encryptedValues["name"] = name
            record.encryptedValues["recovery"] = day.recovery.map { Int64($0) }
            record.encryptedValues["strain"] = day.strain.map { Int64($0) }
            record.encryptedValues["sleep"] = day.sleep.map { Int64($0) }
            return record
        }
        // `.allKeys` overwrites the day without fetching it first: this phone is the only writer.
        let result = try await db.modifyRecords(saving: records, deleting: [], savePolicy: .allKeys)
        for saved in result.saveResults.values { _ = try saved.get() }
        lastPublished = mine
        lastPublishedName = name
    }

    private func fetchFriend() async throws {
        let db = try await database(\.sharedCloudDatabase)
        guard let zone = try await db.allRecordZones().first(where: { $0.zoneID.zoneName == Self.zoneName })
        else {
            setFriend(nil)
            return
        }
        var days: [DuoDay] = []
        var name = ""
        var updated: Date?
        var token: CKServerChangeToken?
        var more = true
        while more {
            let changes = try await db.recordZoneChanges(inZoneWith: zone.zoneID, since: token)
            for modification in changes.modificationResultsByID.values {
                let record = try modification.get().record
                guard record.recordType == Self.recordType, let day = record["day"] as? String else { continue }
                days.append(DuoDay(day: day,
                                   recovery: (record.encryptedValues["recovery"] as Int64?).map { Int($0) },
                                   strain: (record.encryptedValues["strain"] as Int64?).map { Int($0) },
                                   sleep: (record.encryptedValues["sleep"] as Int64?).map { Int($0) }))
                if let modified = record.modificationDate, modified >= (updated ?? .distantPast) {
                    updated = modified
                    name = (record.encryptedValues["name"] as String?) ?? ""
                }
            }
            token = changes.changeToken
            more = changes.moreComing
        }
        setFriend(DuoFriend(name: name, days: days.sorted { $0.day < $1.day }, updated: updated))
    }

    // MARK: - Plumbing

    private func database(_ path: KeyPath<CKContainer, CKDatabase>) async throws -> CKDatabase {
        guard let container else { throw DuoError.unavailable }
        guard try await container.accountStatus() == .available else { throw DuoError.noAccount }
        return container[keyPath: path]
    }

    @discardableResult
    private func enqueue(_ operation: @escaping @MainActor (DuoController) async throws -> Void) -> Task<Void, Never> {
        let previous = tail
        let task = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            self.busy = true
            defer { self.busy = false }
            do {
                try await operation(self)
                self.errorMessage = nil
            } catch {
                self.errorMessage = error.localizedDescription
                self.model?.live.append(log: AppModel.stamped("duo: \(error)"))
            }
        }
        tail = task
        return task
    }

    private func setSharing(_ value: Bool) {
        sharing = value
        UserDefaults.standard.set(value, forKey: Self.sharingKey)
    }

    private func setFriend(_ value: DuoFriend?) {
        friend = value
        if let value, let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: Self.friendKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.friendKey)
        }
    }

    private static func loadFriend() -> DuoFriend? {
        UserDefaults.standard.data(forKey: friendKey).flatMap { try? JSONDecoder().decode(DuoFriend.self, from: $0) }
    }
}

private enum DuoError: LocalizedError {
    case unavailable, noAccount

    var errorDescription: String? {
        switch self {
        case .unavailable: return String(localized: "This build can't use Duo.")
        case .noAccount: return String(localized: "Sign in to iCloud in Settings to use Duo.")
        }
    }
}
#endif
