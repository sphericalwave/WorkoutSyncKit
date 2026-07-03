//
//  WorkoutCalendar.swift
//  WorkoutSyncKit
//
//  Drop-in workout → Apple Calendar mirror.
//
//  `WorkoutCalendar` is generic (no app types); each app keeps a thin
//  `WorkoutCalendarBridge` mapping its `Session` onto this API. Event
//  identity is the deep-link URL, so no model storage is needed to
//  reconcile. Configure `calendarTitle` / `defaultColorHex` at app launch
//  before first use.
//

import SwiftUI

// MARK: - Color <-> hex (generic, reusable)

public extension Color {
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt64(s, radix: 16) else { return nil }
        self.init(
            .sRGB,
            red: Double((v >> 16) & 0xFF) / 255,
            green: Double((v >> 8) & 0xFF) / 255,
            blue: Double(v & 0xFF) / 255
        )
    }

    var hexString: String {
        #if canImport(UIKit)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X",
                      Int(r * 255), Int(g * 255), Int(b * 255))
        #else
        return WorkoutCalendarConfig.defaultColorHex
        #endif
    }
}

#if canImport(UIKit)
import UIKit
#endif

/// Split out so the hex fallback above works on platforms without EventKit.
public enum WorkoutCalendarConfig {
    /// Calendar name shown in Apple Calendar. Set at app launch.
    public static var calendarTitle = "Workout"
    /// Fallback calendar color when the user hasn't picked one.
    public static var defaultColorHex = "#193BE8"
}

#if canImport(EventKit)
import EventKit

/// Generic mirror of timed events into a dedicated, color-configurable system
/// calendar. State (enabled / color / calendar id) lives in `UserDefaults`
/// under public keys so a SwiftUI `@AppStorage` settings screen stays in sync.
public enum WorkoutCalendar {
    public static var calendarTitle: String {
        get { WorkoutCalendarConfig.calendarTitle }
        set { WorkoutCalendarConfig.calendarTitle = newValue }
    }
    public static var defaultColorHex: String {
        get { WorkoutCalendarConfig.defaultColorHex }
        set { WorkoutCalendarConfig.defaultColorHex = newValue }
    }

    public static let enabledKey    = "workoutCalendarEnabled"
    public static let colorKey      = "workoutCalendarColor"
    public static let calendarIdKey = "workoutCalendarId"

    public static let store = EKEventStore()

    public static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    public static var colorHex: String {
        UserDefaults.standard.string(forKey: colorKey) ?? defaultColorHex
    }
    public static var isAuthorized: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    @discardableResult
    public static func requestAccess() async -> Bool {
        do { return try await store.requestFullAccessToEvents() }
        catch { print("[WorkoutCalendar] auth error: \(error)"); return false }
    }

    // MARK: Find-or-create the app calendar in a writable source

    private static func appCalendar() -> EKCalendar? {
        if let id = UserDefaults.standard.string(forKey: calendarIdKey),
           let cal = store.calendar(withIdentifier: id) { return cal }
        guard let source = writableSource() else {
            print("[WorkoutCalendar] no writable calendar source"); return nil
        }
        let cal = EKCalendar(for: .event, eventStore: store)
        cal.title = calendarTitle
        cal.source = source
        if let cg = Color(hex: colorHex)?.cgColor { cal.cgColor = cg }
        do {
            try store.saveCalendar(cal, commit: true)
            UserDefaults.standard.set(cal.calendarIdentifier, forKey: calendarIdKey)
            return cal
        } catch { print("[WorkoutCalendar] saveCalendar: \(error)"); return nil }
    }

    private static func writableSource() -> EKSource? {
        store.sources.first { $0.sourceType == .local }
            ?? store.defaultCalendarForNewEvents?.source
            ?? store.sources.first { $0.sourceType == .calDAV || $0.sourceType == .exchange }
    }

    // MARK: Event identity = the deep-link URL (no model storage needed)

    private static func event(matching url: URL, around date: Date) -> EKEvent? {
        guard let cal = appCalendar() else { return nil }
        let cal0 = Calendar.current
        let start = cal0.date(byAdding: .day, value: -1, to: date) ?? date
        let end = cal0.date(byAdding: .day, value: 1, to: date) ?? date
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: [cal])
        return store.events(matching: pred).first { $0.url == url }
    }

    // MARK: Public API

    @discardableResult
    public static func upsert(title: String, start: Date, end: Date,
                              url: URL, notes: String?) -> Bool {
        guard isAuthorized, let cal = appCalendar() else { return false }
        let ev = event(matching: url, around: start) ?? EKEvent(eventStore: store)
        ev.calendar = cal
        ev.title = title
        ev.startDate = start
        ev.endDate = max(end, start)
        ev.url = url
        ev.notes = notes
        do { try store.save(ev, span: .thisEvent, commit: true); return true }
        catch { print("[WorkoutCalendar] save event: \(error)"); return false }
    }

    public static func remove(url: URL, around date: Date) {
        guard isAuthorized, let ev = event(matching: url, around: date) else { return }
        try? store.remove(ev, span: .thisEvent, commit: true)
    }

    /// Remove every event in the app calendar whose URL starts with `prefix`
    /// AND is not in `keeping`. Scans a ±1y window around `now`. Used to
    /// reconcile a multi-event group (e.g. all segment events for one
    /// session) when the desired set has changed.
    public static func reconcile(urlPrefix prefix: String, keeping: Set<URL>) {
        guard isAuthorized, let cal = appCalendar() else { return }
        let now = Date()
        let start = Calendar.current.date(byAdding: .year, value: -1, to: now) ?? now
        let end = Calendar.current.date(byAdding: .year, value: 1, to: now) ?? now
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: [cal])
        for ev in store.events(matching: pred) {
            guard let u = ev.url, u.absoluteString.hasPrefix(prefix),
                  !keeping.contains(u) else { continue }
            try? store.remove(ev, span: .thisEvent, commit: false)
        }
        try? store.commit()
    }

    /// Wipe every event in the app calendar but keep the calendar itself.
    public static func removeAllEvents() {
        guard isAuthorized, let cal = appCalendar() else { return }
        let now = Date()
        let start = Calendar.current.date(byAdding: .year, value: -10, to: now) ?? now
        let end = Calendar.current.date(byAdding: .year, value: 1, to: now) ?? now
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: [cal])
        for ev in store.events(matching: pred) {
            try? store.remove(ev, span: .thisEvent, commit: false)
        }
        try? store.commit()
    }

    public static func setColor(hex: String) {
        UserDefaults.standard.set(hex, forKey: colorKey)
        guard isAuthorized, let cal = appCalendar(),
              let cg = Color(hex: hex)?.cgColor else { return }
        cal.cgColor = cg
        try? store.saveCalendar(cal, commit: true)
    }

    /// Full teardown: delete the app calendar and forget its id.
    public static func disable() {
        if isAuthorized,
           let id = UserDefaults.standard.string(forKey: calendarIdKey),
           let cal = store.calendar(withIdentifier: id) {
            try? store.removeCalendar(cal, commit: true)
        }
        UserDefaults.standard.removeObject(forKey: calendarIdKey)
    }
}
#endif
