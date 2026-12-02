import SwiftData
import XCTest

@testable import foqos

final class BreakHistoryExportTests: ModelRegressionTestCase {
  func testExportsBreaksAcrossAnExtensionTimerAndSessionEnd() throws {
    let profile = BlockedProfiles(name: "Work, deep", enableBreaks: true, allowMultipleBreaks: true)
    context.insert(profile)
    let session = BlockedProfileSession.createSession(
      in: context, withTag: "manual", withProfile: profile)
    defer { SharedData.flushActiveSession() }
    session.startTime = referenceDate
    SharedData.createActiveSharedSession(for: session.toSnapshot())

    session.startBreak(at: referenceDate.addingTimeInterval(60))
    SharedData.endBreak(
      date: referenceDate.addingTimeInterval(180),
      allowMultipleBreaks: true, totalAllowanceInSeconds: 900)
    BlockedProfileSession.upsertSessionFromSnapshot(
      in: context, withSnapshot: try XCTUnwrap(SharedData.getActiveSharedSession()))

    session.startBreak(at: referenceDate.addingTimeInterval(300))
    let snapshot = try XCTUnwrap(SharedData.getActiveSharedSession())
    let endedAt = referenceDate.addingTimeInterval(480)
    var completedSnapshot = snapshot
    completedSnapshot.endTime = endedAt
    BlockedProfileSession.upsertSessionFromSnapshot(in: context, withSnapshot: completedSnapshot)
    try context.save()

    let reader = freshContext()
    let sessions = try DataExporter.exportSessionsCSV(forProfileIDs: [profile.id], in: reader)
    XCTAssertEqual(sessions.split(separator: "\n").count, 2)
    XCTAssertTrue(sessions.hasSuffix(",2,300.0"))

    let breaks = try DataExporter.exportSessionsCSV(
      forProfileIDs: [profile.id], in: reader, content: .breaks)
    XCTAssertEqual(
      breaks,
      """
      session_id,profile_name,break_start_time,break_end_time,duration_seconds
      \(session.id),"Work, deep",2023-11-14T22:14:20.000Z,2023-11-14T22:16:20.000Z,120.0
      \(session.id),"Work, deep",2023-11-14T22:18:20.000Z,2023-11-14T22:21:20.000Z,180.0
      """)
  }

  func testNewSessionWithoutBreaksExportsZeroCount() throws {
    let profile = BlockedProfiles(name: "Focus")
    context.insert(profile)
    context.insert(BlockedProfileSession(tag: "manual", blockedProfile: profile))
    try context.save()

    let sessions = try DataExporter.exportSessionsCSV(
      forProfileIDs: [profile.id], in: freshContext())
    XCTAssertTrue(sessions.hasSuffix(",0,0.0"))
  }

  func testLegacySessionExportsKnownBreakWithoutGuessingCount() throws {
    let profile = configuredProfile()
    context.insert(profile)
    try context.save()
    BlockedProfileSession.upsertSessionFromSnapshot(
      in: context, withSnapshot: sessionSnapshot(profileID: profile.id))
    try context.save()

    let sessions = try DataExporter.exportSessionsCSV(forProfileIDs: [profile.id], in: context)
    XCTAssertTrue(sessions.hasSuffix(",,240.0"))

    let breaks = try DataExporter.exportSessionsCSV(
      forProfileIDs: [profile.id], in: context, content: .breaks)
    XCTAssertEqual(breaks.split(separator: "\n").count, 2)
    XCTAssertTrue(breaks.hasSuffix(",120.0"))
  }
}
