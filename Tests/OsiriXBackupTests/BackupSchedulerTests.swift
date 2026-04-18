import XCTest

final class BackupSchedulerTests: XCTestCase {

    // MARK: - OsiriXBackupSchedule – initialization

    func testScheduleDefaultsAreCorrect() {
        let schedule = OsiriXBackupSchedule()

        XCTAssertFalse(schedule.scheduleID.isEmpty)
        XCTAssertEqual(schedule.name, "")
        XCTAssertEqual(schedule.backupType, .full)
        XCTAssertTrue(schedule.enabled)
        XCTAssertNil(schedule.nextRunDate)
        XCTAssertNil(schedule.cronExpression)
        XCTAssertNil(schedule.studyFilter)
        XCTAssertTrue(schedule.destinationAETs.isEmpty)
        XCTAssertEqual(schedule.maxStudiesPerRun, UInt.max)
        XCTAssertTrue(schedule.notificationSettings.isEmpty)
    }

    func testScheduleIDIsUniquePerInstance() {
        let a = OsiriXBackupSchedule()
        let b = OsiriXBackupSchedule()
        XCTAssertNotEqual(a.scheduleID, b.scheduleID)
    }

    // MARK: - OsiriXBackupSchedule – shouldRunNow

    func testShouldRunNowReturnsFalseWhenDisabled() {
        let schedule = OsiriXBackupSchedule()
        schedule.enabled = false
        schedule.nextRunDate = Date.distantPast

        XCTAssertFalse(schedule.shouldRunNow())
    }

    func testShouldRunNowReturnsFalseWhenNoNextRunDate() {
        let schedule = OsiriXBackupSchedule()
        schedule.enabled = true
        schedule.nextRunDate = nil

        XCTAssertFalse(schedule.shouldRunNow())
    }

    func testShouldRunNowReturnsTrueWhenNextRunDateIsInThePast() {
        let schedule = OsiriXBackupSchedule()
        schedule.enabled = true
        schedule.nextRunDate = Date.distantPast

        XCTAssertTrue(schedule.shouldRunNow())
    }

    func testShouldRunNowReturnsFalseWhenNextRunDateIsInTheFuture() {
        let schedule = OsiriXBackupSchedule()
        schedule.enabled = true
        schedule.nextRunDate = Date.distantFuture

        XCTAssertFalse(schedule.shouldRunNow())
    }

    // MARK: - OsiriXBackupSchedule – calculateNextRunDate

    func testCalculateNextRunDateReturnsNilWithoutCronExpression() {
        let schedule = OsiriXBackupSchedule()
        let result = schedule.calculateNextRunDate(from: Date())

        XCTAssertNil(result)
        XCTAssertNil(schedule.nextRunDate)
    }

    func testCalculateNextRunDateClearsStaleNextRunDateWithoutCronExpression() {
        let schedule = OsiriXBackupSchedule()
        schedule.nextRunDate = Date.distantPast
        schedule.cronExpression = nil

        let result = schedule.calculateNextRunDate(from: Date())

        XCTAssertNil(result)
        XCTAssertNil(schedule.nextRunDate)
    }

    func testCalculateNextRunDateReturnsNilForInvalidCronExpression() {
        let schedule = OsiriXBackupSchedule()
        schedule.cronExpression = "invalid"
        let result = schedule.calculateNextRunDate(from: Date())

        XCTAssertNil(result)
        XCTAssertNil(schedule.nextRunDate)
    }

    func testCalculateNextRunDateSetsNextRunDate() {
        let schedule = OsiriXBackupSchedule()
        schedule.cronExpression = "0 2 * * *"
        let reference = makeDateWithHour(1, minute: 30)

        let result = schedule.calculateNextRunDate(from: reference)

        XCTAssertNotNil(result)
        XCTAssertEqual(schedule.nextRunDate, result)
        // Next run should be after reference
        if let nextDate = result {
            XCTAssertGreaterThan(nextDate, reference)
        }
    }

    func testCalculateNextRunDateComputesCorrectTime() {
        let schedule = OsiriXBackupSchedule()
        schedule.cronExpression = "30 14 * * *"
        let reference = makeDateWithHour(10, minute: 0)

        let result = schedule.calculateNextRunDate(from: reference)

        XCTAssertNotNil(result)
        if let result {
            let calendar = Calendar.current
            let components = calendar.dateComponents([.hour, .minute], from: result)
            XCTAssertEqual(components.hour, 14)
            XCTAssertEqual(components.minute, 30)
        }
    }

    // MARK: - OsiriXBackupSchedule – matchesStudy

    func testMatchesStudyReturnsTrueWhenNoFilter() {
        let schedule = OsiriXBackupSchedule()
        schedule.studyFilter = nil
        let study = MockDicomStudy(uid: "uid1", name: "Study", modality: "CT", date: Date())

        XCTAssertTrue(schedule.matchesStudy(study))
    }

    func testMatchesStudyAppliesPredicateFilter() {
        let schedule = OsiriXBackupSchedule()
        schedule.studyFilter = NSPredicate(format: "modality == %@", "MR")

        let ctStudy = MockDicomStudy(uid: "uid1", name: "CT Study", modality: "CT", date: Date())
        let mrStudy = MockDicomStudy(uid: "uid2", name: "MR Study", modality: "MR", date: Date())

        XCTAssertFalse(schedule.matchesStudy(ctStudy))
        XCTAssertTrue(schedule.matchesStudy(mrStudy))
    }

    // MARK: - OsiriXSmartScheduler – initialization

    func testSmartSchedulerDefaultsAreCorrect() {
        let scheduler = OsiriXSmartScheduler()

        XCTAssertTrue(scheduler.schedules.count == 0)
        XCTAssertTrue(scheduler.enableSmartScheduling)
        XCTAssertTrue(scheduler.enablePredictiveScheduling)
    }

    // MARK: - OsiriXSmartScheduler – createSmartScheduleBasedOnUsagePatterns

    func testCreateSmartScheduleAddsTwoSchedulesWhenEnabled() {
        let scheduler = OsiriXSmartScheduler()
        scheduler.enablePredictiveScheduling = true
        scheduler.createSmartScheduleBasedOnUsagePatterns()

        XCTAssertEqual(scheduler.schedules.count, 2)
    }

    func testCreateSmartScheduleDoesNothingWhenPredictiveDisabled() {
        let scheduler = OsiriXSmartScheduler()
        scheduler.enablePredictiveScheduling = false
        scheduler.createSmartScheduleBasedOnUsagePatterns()

        XCTAssertEqual(scheduler.schedules.count, 0)
    }

    func testCreateSmartScheduleIncrementalAndFullAreAdded() {
        let scheduler = OsiriXSmartScheduler()
        scheduler.createSmartScheduleBasedOnUsagePatterns()

        let schedules = scheduler.schedules.compactMap { $0 as? OsiriXBackupSchedule }
        let types = Set(schedules.map { $0.backupType.rawValue })

        XCTAssertTrue(types.contains(OsiriXBackupType.incremental.rawValue))
        XCTAssertTrue(types.contains(OsiriXBackupType.full.rawValue))
    }

    func testCreateSmartScheduleSetsNextRunDate() {
        let scheduler = OsiriXSmartScheduler()
        scheduler.createSmartScheduleBasedOnUsagePatterns()

        let schedules = scheduler.schedules.compactMap { $0 as? OsiriXBackupSchedule }
        for schedule in schedules {
            XCTAssertNotNil(schedule.nextRunDate, "Schedule '\(schedule.name)' should have nextRunDate set")
        }
    }

    func testCreateSmartScheduleUpdatesExistingEntriesWithoutChangingIDs() {
        let scheduler = OsiriXSmartScheduler()
        scheduler.createSmartScheduleBasedOnUsagePatterns()
        let firstSchedules = scheduler.schedules.compactMap { $0 as? OsiriXBackupSchedule }
        let firstIDs = Dictionary(uniqueKeysWithValues: firstSchedules.map { ($0.name, $0.scheduleID) })

        scheduler.createSmartScheduleBasedOnUsagePatterns()

        let schedules = scheduler.schedules.compactMap { $0 as? OsiriXBackupSchedule }
        XCTAssertEqual(schedules.count, 2)
        XCTAssertEqual(schedules.first { $0.name == "Smart Incremental" }?.scheduleID, firstIDs["Smart Incremental"])
        XCTAssertEqual(schedules.first { $0.name == "Smart Full" }?.scheduleID, firstIDs["Smart Full"])
    }

    // MARK: - OsiriXSmartScheduler – pauseSchedulesDuringPeakHours

    func testPauseSchedulesDuringPeakHoursDisablesEnabledSchedules() {
        let scheduler = OsiriXSmartScheduler()
        let schedule = OsiriXBackupSchedule()
        schedule.enabled = true
        scheduler.schedules.add(schedule)

        // Use an hour clearly in peak range (9am)
        let peakDate = makeDateWithHour(9, minute: 0)
        scheduler.pauseSchedulesDuringPeakHours(date: peakDate)

        XCTAssertFalse(schedule.enabled)
    }

    func testPauseSchedulesDuringOffPeakHoursDoesNotDisableSchedule() {
        let scheduler = OsiriXSmartScheduler()
        let schedule = OsiriXBackupSchedule()
        schedule.enabled = true
        scheduler.schedules.add(schedule)

        // Use an hour clearly outside peak range (3am)
        let offPeakDate = makeDateWithHour(3, minute: 0)
        scheduler.pauseSchedulesDuringPeakHours(date: offPeakDate)

        XCTAssertTrue(schedule.enabled)
    }

    func testPauseAndResumeCycleRestoresScheduleEnabled() {
        let scheduler = OsiriXSmartScheduler()
        let schedule = OsiriXBackupSchedule()
        schedule.enabled = true
        scheduler.schedules.add(schedule)

        // Pause during peak hours
        scheduler.pauseSchedulesDuringPeakHours(date: makeDateWithHour(10, minute: 0))
        XCTAssertFalse(schedule.enabled)

        // Resume during off-peak hours
        scheduler.pauseSchedulesDuringPeakHours(date: makeDateWithHour(2, minute: 0))
        XCTAssertTrue(schedule.enabled)
    }

    func testPauseDoesNotReenableManuallyDisabledSchedule() {
        let scheduler = OsiriXSmartScheduler()
        let schedule = OsiriXBackupSchedule()
        schedule.enabled = false // Manually disabled, not by scheduler
        scheduler.schedules.add(schedule)

        // Off-peak time should NOT re-enable a manually disabled schedule
        scheduler.pauseSchedulesDuringPeakHours(date: makeDateWithHour(2, minute: 0))
        XCTAssertFalse(schedule.enabled)
    }

    // MARK: - OsiriXSmartScheduler – suggestedBackupTimes

    func testSuggestedBackupTimesReturnsEmptyForZeroDays() {
        let scheduler = OsiriXSmartScheduler()
        let suggestions = scheduler.suggestedBackupTimes(forNext: 0)

        XCTAssertTrue(suggestions.isEmpty)
    }

    func testSuggestedBackupTimesReturnsEmptyForNegativeDays() {
        let scheduler = OsiriXSmartScheduler()
        let suggestions = scheduler.suggestedBackupTimes(forNext: -1)

        XCTAssertTrue(suggestions.isEmpty)
    }

    func testSuggestedBackupTimesReturnsThreeHoursPerDayInFuture() {
        let scheduler = OsiriXSmartScheduler()
        let suggestions = scheduler.suggestedBackupTimes(forNext: 3)

        // All suggestions must be in the future
        let now = Date()
        for suggestion in suggestions {
            XCTAssertGreaterThan(suggestion, now, "Suggestion \(suggestion) should be in the future")
        }
    }

    func testSuggestedBackupTimesAreInHours2Through4() {
        let scheduler = OsiriXSmartScheduler()
        // Use 2 days to ensure we get suggestions at hours 2, 3, 4
        let suggestions = scheduler.suggestedBackupTimes(forNext: 2)

        let calendar = Calendar.current
        for suggestion in suggestions {
            let hour = calendar.component(.hour, from: suggestion)
            XCTAssertTrue((2...4).contains(hour), "Suggestion hour \(hour) should be in 2...4")
        }
    }

    // MARK: - Helpers

    private func makeDateWithHour(_ hour: Int, minute: Int) -> Date {
        var components = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        components.hour = hour
        components.minute = minute
        components.second = 0
        return Calendar.current.date(from: components) ?? Date()
    }
}
