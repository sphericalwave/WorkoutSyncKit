//
//  WorkoutHealth.swift
//  WorkoutSyncKit
//
//  Drop-in workout → Apple Health mirror.
//
//  `WorkoutHealth` is generic (no app types) so this file can be copied
//  verbatim into any workout app. Each app keeps a thin
//  `WorkoutHealthBridge` mapping its `Session` onto this API.
//  Workout identity is `HKMetadataKeyExternalUUID`, so no model storage is
//  needed to reconcile.
//

#if canImport(HealthKit)
import HealthKit

/// Generic mirror of timed workout sessions into Apple Health.
@MainActor
public enum WorkoutHealth {
    public static let enabledKey      = "workoutHealthEnabled"
    public static let lastSyncedAtKey = "workoutHealthLastSyncedAt"

    public static let store = HKHealthStore()

    public static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    public static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    public static var isAuthorized: Bool {
        store.authorizationStatus(for: .workoutType()) == .sharingAuthorized
    }

    @discardableResult
    public static func requestAccess() async -> Bool {
        guard isAvailable else { return false }
        let toShare: Set<HKSampleType> = [.workoutType(), HKQuantityType(.heartRate)]
        do {
            try await store.requestAuthorization(toShare: toShare, read: [])
            return isAuthorized
        } catch {
            print("[WorkoutHealth] auth error: \(error)")
            return false
        }
    }

    // MARK: Identity — HKMetadataKeyExternalUUID

    private static func existing(uuid: String) async -> HKWorkout? {
        guard isAvailable else { return nil }
        let predicate = HKQuery.predicateForObjects(
            withMetadataKey: HKMetadataKeyExternalUUID,
            operatorType: .equalTo,
            value: uuid
        )
        return await withCheckedContinuation { cont in
            store.execute(HKSampleQuery(
                sampleType: .workoutType(),
                predicate: predicate,
                limit: 1,
                sortDescriptors: nil
            ) { _, samples, _ in
                cont.resume(returning: samples?.first as? HKWorkout)
            })
        }
    }

    // MARK: Public API

    @discardableResult
    public static func upsert(
        uuid: String,
        activityType: HKWorkoutActivityType,
        start: Date,
        end: Date,
        metadata: [String: Any] = [:],
        heartRate: [(date: Date, bpm: Int)] = []
    ) async -> HKWorkout? {
        guard isAuthorized else { return nil }
        let old = await existing(uuid: uuid)
        var meta = metadata
        meta[HKMetadataKeyExternalUUID] = uuid
        let clampedEnd = max(end, start.addingTimeInterval(1))
        let config = HKWorkoutConfiguration()
        config.activityType = activityType
        config.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: nil)
        do {
            try await builder.beginCollection(at: start)
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                builder.addMetadata(meta) { _, error in
                    if let error { cont.resume(throwing: error) } else { cont.resume() }
                }
            }
            if !heartRate.isEmpty,
               store.authorizationStatus(for: HKQuantityType(.heartRate)) == .sharingAuthorized {
                let hrType = HKQuantityType(.heartRate)
                let unit = HKUnit.count().unitDivided(by: .minute())
                let samples = heartRate.map { r in
                    HKQuantitySample(type: hrType,
                                     quantity: HKQuantity(unit: unit, doubleValue: Double(r.bpm)),
                                     start: r.date, end: r.date)
                }
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    builder.add(samples) { _, error in
                        if let error { cont.resume(throwing: error) } else { cont.resume() }
                    }
                }
            }
            try await builder.endCollection(at: clampedEnd)
            let workout = try await builder.finishWorkout()
            if let old { try? await store.delete(old) }
            return workout
        } catch {
            print("[WorkoutHealth] upsert: \(error)")
            return nil
        }
    }

    /// Delete all app workouts whose external UUID starts with `prefix` and is
    /// NOT in `keeping`. Scans only workouts saved by this app.
    public static func reconcile(uuidPrefix prefix: String, keeping: Set<String>) async {
        guard isAuthorized, isAvailable else { return }
        let workouts: [HKWorkout] = await withCheckedContinuation { cont in
            store.execute(HKSampleQuery(
                sampleType: .workoutType(),
                predicate: HKQuery.predicateForObjects(from: .default()),
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, _ in
                cont.resume(returning: (samples as? [HKWorkout]) ?? [])
            })
        }
        let stale = workouts.filter { w in
            guard let id = w.metadata?[HKMetadataKeyExternalUUID] as? String else { return false }
            return id.hasPrefix(prefix) && !keeping.contains(id)
        }
        if !stale.isEmpty { try? await store.delete(stale) }
    }

    /// Wipe all workouts saved by this app.
    public static func removeAllAppWorkouts() async {
        guard isAuthorized, isAvailable else { return }
        let workouts: [HKWorkout] = await withCheckedContinuation { cont in
            store.execute(HKSampleQuery(
                sampleType: .workoutType(),
                predicate: HKQuery.predicateForObjects(from: .default()),
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, _ in
                cont.resume(returning: (samples as? [HKWorkout]) ?? [])
            })
        }
        if !workouts.isEmpty { try? await store.delete(workouts) }
    }
}
#endif

