# WorkoutSyncKit

Drop-in workout mirrors for Apple Health and Apple Calendar. Both APIs are generic —
no app-specific types — so each host app writes a thin bridge mapping its own session
type onto this API.

## Requirements

- iOS 17+ / macOS 14+
- Swift 5.9+

## Installation

```swift
.package(url: "https://github.com/sphericalwave/WorkoutSyncKit.git", branch: "main")
```

## Overview

- `WorkoutHealth` — mirrors a workout to Apple Health; identity is `HKMetadataKeyExternalUUID`, so no local model storage is needed to reconcile
- `WorkoutCalendar` / `WorkoutCalendarConfig` — mirrors a workout to Apple Calendar; identity is the event's deep-link URL. Configure `calendarTitle` / `defaultColorHex` at app launch before first use

## Dependencies

None.
