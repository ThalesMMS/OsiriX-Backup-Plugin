import Foundation
#if canImport(OsiriXAPI)
import OsiriXAPI
#endif

@objcMembers
public final class OsiriXBackupSchedule: NSObject {
    public var scheduleID: String
    public var name: String
    public var backupType: OsiriXBackupType
    public var enabled: Bool
    public var nextRunDate: Date?
    public var cronExpression: String?
    public var studyFilter: NSPredicate?
    public var destinationAETs: [String]
    public var maxStudiesPerRun: UInt
    public var notificationSettings: [String: Any]

    public override init() {
        self.scheduleID = UUID().uuidString
        self.name = ""
        self.backupType = .full
        self.enabled = true
        self.nextRunDate = nil
        self.cronExpression = nil
        self.studyFilter = nil
        self.destinationAETs = []
        self.maxStudiesPerRun = .max
        self.notificationSettings = [:]
        super.init()
    }

    /// Determine whether the schedule is due to run at the current time.
    /// - Returns: `true` if the schedule is enabled and the current date/time is greater than or equal to `nextRunDate`, `false` otherwise.
    public func shouldRunNow() -> Bool {
        guard enabled else { return false }
        guard let nextRunDate else { return false }
        return Date() >= nextRunDate
    }

    /// Compute and store the next scheduled run time based on the schedule's cron expression.
    /// - Parameters:
    ///   - referenceDate: The date from which to search for the next matching cron time (defaults to now).
    /// - Returns: The next run `Date` if a cron expression exists and a future match is found; `nil` if no cron expression is set, the expression is invalid, or no matching date could be determined.
    public func calculateNextRunDate(from referenceDate: Date = Date()) -> Date? {
        guard let expression = cronExpression else {
            nextRunDate = nil
            return nil
        }
        nextRunDate = CronExpression(expression: expression)?.nextDate(after: referenceDate)
        return nextRunDate
    }

    /// Checks whether a DICOM study satisfies the schedule's optional filter.
    /// - Parameter study: The `DicomStudy` to evaluate against the schedule's `studyFilter`.
    /// - Returns: `true` if the study matches the filter or if no filter is configured, `false` otherwise.
    public func matchesStudy(_ study: DicomStudy) -> Bool {
        guard let filter = studyFilter else { return true }
        return filter.evaluate(with: study)
    }
}

@objcMembers
public final class OsiriXSmartScheduler: NSObject {
    public private(set) var schedules: NSMutableArray
    public var enableSmartScheduling: Bool
    public var enablePredictiveScheduling: Bool
    private var schedulerPausedScheduleIDs = Set<String>()

    public override init() {
        self.schedules = NSMutableArray()
        self.enableSmartScheduling = true
        self.enablePredictiveScheduling = true
        super.init()
    }

    /// Initiates analysis of historical backup activity to identify scheduling patterns.
    /// 
    /// Triggers the smart scheduler's analysis routines and emits a log entry indicating the operation has started.
    public func analyzeBackupPatterns() {
        NSLog("[SmartScheduler] Analyzing backup patterns...")
    }

    /// Suggests the next recommended backup time for a given DICOM study based on modality and scheduler settings.
    /// - Parameter study: The `DicomStudy` used to derive modality information for scheduling decisions.
    /// - Returns: The next matching `Date` for the chosen cron schedule (typically hour:00). If smart scheduling is disabled the default 2:00 schedule is used. If cron computation fails, returns a fallback of one hour from now.
    public func optimalBackupTime(for study: DicomStudy) -> Date {
        guard enableSmartScheduling else {
            return CronExpression.simple(hour: 2, minute: 0).nextDate(after: Date()) ?? Date().addingTimeInterval(3600)
        }

        let modality = ((lookupValue(forKey: "series", in: study) as? [Any])?.first).flatMap { lookupValue(forKey: "modality", in: $0 as AnyObject?) as? String } ?? ""
        var optimalHour = 2
        if modality == "CT" || modality == "MR" {
            optimalHour = 3
        } else if modality == "CR" || modality == "DX" {
            optimalHour = 23
        }
        return CronExpression.simple(hour: optimalHour, minute: 0).nextDate(after: Date()) ?? Date().addingTimeInterval(3600)
    }

    /// Creates and adds two predefined smart schedules to the scheduler when predictive scheduling is enabled.
    ///
    /// The method adds:
    /// - a "Smart Incremental" schedule configured for incremental backups at 03:00 daily with `maxStudiesPerRun = 50`, and
    /// - a "Smart Full" schedule configured for full backups at 02:00 on Sundays.
    /// Each schedule's next run date is calculated before it is added to `schedules`.
    public func createSmartScheduleBasedOnUsagePatterns() {
        guard enablePredictiveScheduling else { return }

        upsertSmartSchedule(
            name: "Smart Incremental",
            backupType: .incremental,
            cronExpression: "0 3 * * *",
            maxStudiesPerRun: 50
        )

        upsertSmartSchedule(
            name: "Smart Full",
            backupType: .full,
            cronExpression: "0 2 * * 0",
            maxStudiesPerRun: .max
        )
    }

    /// Adjusts backup schedules in response to current network conditions.
    ///
    /// Intended to modify scheduling behavior (for example, throttling or delaying runs)
    /// based on available network capacity and connectivity.
    public func adjustScheduleForNetworkConditions() {
        NSLog("[SmartScheduler] Adjusting schedules based on network conditions")
    }

    /// Initiates prediction of the next optimal backup window.
    /// 
    /// Does nothing when predictive scheduling is disabled.
    public func predictNextBackupWindow() {
        guard enablePredictiveScheduling else { return }
        NSLog("[SmartScheduler] Predicting next optimal backup window")
    }

    /// Pauses enabled schedules during peak hours (8–18) and resumes those paused by the scheduler afterward.
    /// 
    /// When the given reference date falls within peak hours (inclusive 8 through 18), any schedule that is currently enabled will be disabled and its `scheduleID` recorded in `schedulerPausedScheduleIDs`. When the reference date falls outside peak hours, any schedule whose `scheduleID` is present in `schedulerPausedScheduleIDs` will be re-enabled and removed from the set.
    /// - Parameters:
    ///   - date: Reference date used to determine the current hour (defaults to `Date()`).
    public func pauseSchedulesDuringPeakHours(date: Date = Date()) {
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: date)
        let isPeak = hour >= 8 && hour <= 18

        for schedule in schedules.compactMap({ $0 as? OsiriXBackupSchedule }) {
            if isPeak, schedule.enabled {
                NSLog("[SmartScheduler] Pausing schedule during peak hours: %@", schedule.name)
                schedulerPausedScheduleIDs.insert(schedule.scheduleID)
                schedule.enabled = false
            } else if !isPeak, schedulerPausedScheduleIDs.contains(schedule.scheduleID) {
                NSLog("[SmartScheduler] Resuming schedule after peak hours: %@", schedule.name)
                schedule.enabled = true
                schedulerPausedScheduleIDs.remove(schedule.scheduleID)
            }
        }
    }

    /// Generate candidate backup Date values for the coming days at fixed low-usage hours.
    /// - Parameter days: Number of calendar days (starting from today) to produce suggestions for; if `days` is less than or equal to zero this returns an empty array.
    /// - Returns: An array of `Date` values at 2:00, 3:00, and 4:00 for each day within the next `days` days that are strictly later than the current time.
    public func suggestedBackupTimes(forNext days: Int) -> [Date] {
        guard days > 0 else { return [] }
        var suggestions: [Date] = []
        let calendar = Calendar.current
        let now = Date()

        for dayOffset in 0..<days {
            guard let baseDate = calendar.date(byAdding: .day, value: dayOffset, to: now) else { continue }
            for hour in 2...4 {
                var components = calendar.dateComponents([.year, .month, .day], from: baseDate)
                components.hour = hour
                components.minute = 0
                if let suggestion = calendar.date(from: components), suggestion > now {
                    suggestions.append(suggestion)
                }
            }
        }
        return suggestions
    }

    private func upsertSmartSchedule(
        name: String,
        backupType: OsiriXBackupType,
        cronExpression: String,
        maxStudiesPerRun: UInt
    ) {
        let existingSchedules = schedules.compactMap { $0 as? OsiriXBackupSchedule }
        let matchingSchedules = existingSchedules.filter { $0.name == name }
        let schedule = matchingSchedules.first ?? OsiriXBackupSchedule()

        for duplicate in matchingSchedules.dropFirst() {
            schedules.remove(duplicate)
        }

        schedule.name = name
        schedule.backupType = backupType
        schedule.cronExpression = cronExpression
        schedule.enabled = true
        schedule.maxStudiesPerRun = maxStudiesPerRun
        _ = schedule.calculateNextRunDate()

        if matchingSchedules.isEmpty {
            schedules.add(schedule)
        }
    }
}

struct CronExpression {
    let minute: CronField
    let hour: CronField
    let day: CronField
    let month: CronField
    let weekday: CronField

    init?(expression: String) {
        let parts = expression.split(separator: " ")
        guard parts.count == 5 else { return nil }
        guard let minute = CronField(String(parts[0]), range: 0...59),
              let hour = CronField(String(parts[1]), range: 0...23),
              let day = CronField(String(parts[2]), range: 1...31),
              let month = CronField(String(parts[3]), range: 1...12),
              let weekday = CronField(String(parts[4]), range: 0...6) else { return nil }
        self.minute = minute
        self.hour = hour
        self.day = day
        self.month = month
        self.weekday = weekday
    }

    /// Create a cron expression that triggers at the specified hour and minute every day.
    /// - Parameters:
    ///   - hour: Hour of day in 0...23.
    ///   - minute: Minute in 0...59.
    /// - Returns: A `CronExpression` matching the given hour and minute on every day; if parsing the generated string fails, returns an equivalent `CronExpression` constructed from explicit field values.
    static func simple(hour: Int, minute: Int) -> CronExpression {
        return CronExpression(expression: "\(minute) \(hour) * * *") ?? CronExpression(minute: .any(range: 0...59), hour: .any(range: 0...23), day: .any(range: 1...31), month: .any(range: 1...12), weekday: .any(range: 0...6))
    }

    private init(minute: CronField, hour: CronField, day: CronField, month: CronField, weekday: CronField) {
        self.minute = minute
        self.hour = hour
        self.day = day
        self.month = month
        self.weekday = weekday
    }

    /// Finds the next Date strictly after the provided date that matches this cron expression.
    /// - Returns: A `Date` strictly greater than the input that satisfies all cron fields, or `nil` if no matching date is found within 366 days or if required calendar calculations fail.
    func nextDate(after date: Date) -> Date? {
        let calendar = Calendar.current
        guard let searchLimit = calendar.date(byAdding: .day, value: 366, to: date) else {
            return nil
        }

        var baseComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        baseComponents.second = 0
        baseComponents.nanosecond = 0
        let normalizedBase = calendar.date(from: baseComponents) ?? date
        var next = calendar.date(byAdding: .minute, value: 1, to: normalizedBase) ?? normalizedBase.addingTimeInterval(60)
        while next <= searchLimit {
            let components = calendar.dateComponents([.minute, .hour, .day, .month, .weekday, .year], from: next)
            let dayMatch = day.matches(components.day ?? 0)
            let weekdayMatch = weekday.matches((components.weekday ?? 1) - 1)
            let calendarDayMatch = day.isWildcard || weekday.isWildcard
                ? dayMatch && weekdayMatch
                : dayMatch || weekdayMatch

            if minute.matches(components.minute ?? 0) &&
                hour.matches(components.hour ?? 0) &&
                month.matches(components.month ?? 0) &&
                calendarDayMatch {
                return next
            }

            guard let advanced = calendar.date(byAdding: .minute, value: 1, to: next) else {
                break
            }
            next = advanced
        }
        return nil
    }
}

struct CronField {
    enum Representation {
        case any
        case values(Set<Int>)
    }

    let representation: Representation
    let range: ClosedRange<Int>

    init?(_ value: String, range: ClosedRange<Int>) {
        self.range = range
        if value == "*" {
            representation = .any
            return
        }

        var values = Set<Int>()
        for token in value.split(separator: ",") {
            if token.contains("-") {
                let bounds = token.split(separator: "-")
                guard bounds.count == 2,
                      let start = Int(bounds[0]),
                      let end = Int(bounds[1]) else { return nil }
                guard range.contains(start), range.contains(end), start <= end else { return nil }
                for raw in start...end {
                    values.insert(raw)
                }
            } else if let intValue = Int(token), range.contains(intValue) {
                values.insert(intValue)
            } else {
                return nil
            }
        }
        representation = .values(values)
    }

    /// Create a cron field that matches any value in the specified inclusive range.
    /// - Parameter range: The allowed numeric range for the field (inclusive).
    /// - Returns: A `CronField` whose representation is `.any` and that considers only values within `range`.
    static func any(range: ClosedRange<Int>) -> CronField {
        CronField(representation: .any, range: range)
    }

    private init(representation: Representation, range: ClosedRange<Int>) {
        self.representation = representation
        self.range = range
    }

    /// Checks whether a given integer matches this cron field's allowed values.
    /// - Parameter value: The integer to test against the field.
    /// - Returns: `true` if `value` falls within the field's configured range and is allowed by the field (either any value or one of the explicit values), `false` otherwise.
    func matches(_ value: Int) -> Bool {
        guard range.contains(value) else { return false }
        switch representation {
        case .any:
            return true
        case .values(let values):
            return values.contains(value)
        }
    }

    var isWildcard: Bool {
        if case .any = representation { return true }
        return false
    }
}
