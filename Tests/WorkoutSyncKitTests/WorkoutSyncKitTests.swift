import XCTest
import SwiftUI
@testable import WorkoutSyncKit

final class WorkoutSyncKitTests: XCTestCase {

    func testColorHexRoundTrip() {
        XCTAssertNotNil(Color(hex: "#193BE8"))
        XCTAssertNotNil(Color(hex: "FF9F0A"))
        XCTAssertNil(Color(hex: "xyz"))
        XCTAssertNil(Color(hex: "#12345"))
    }

    func testConfigDefaults() {
        XCTAssertEqual(WorkoutCalendarConfig.calendarTitle, "Workout")
        XCTAssertEqual(WorkoutCalendarConfig.defaultColorHex, "#193BE8")
    }

    #if canImport(EventKit)
    func testCalendarKeysStableForAppStorage() {
        // Apps bind @AppStorage to these — renaming loses user settings.
        XCTAssertEqual(WorkoutCalendar.enabledKey, "workoutCalendarEnabled")
        XCTAssertEqual(WorkoutCalendar.colorKey, "workoutCalendarColor")
        XCTAssertEqual(WorkoutCalendar.calendarIdKey, "workoutCalendarId")
    }
    #endif

    #if canImport(HealthKit)
    func testHealthKeysStableForAppStorage() {
        XCTAssertEqual(WorkoutHealth.enabledKey, "workoutHealthEnabled")
        XCTAssertEqual(WorkoutHealth.lastSyncedAtKey, "workoutHealthLastSyncedAt")
    }
    #endif
}
