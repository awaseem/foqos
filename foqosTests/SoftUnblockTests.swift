import DeviceActivity
import ManagedSettings
import XCTest

@testable import foqos

final class SoftUnblockTests: XCTestCase {
  func testStrategyConfigurationRoundTrips() {
    let configuration = SoftUnblockStrategyData(
      accessDurationInMinutes: 30,
      maximumUnblockCount: 6,
      allowanceResetIntervalInMinutes: 720
    )
    let encoded = SoftUnblockStrategyData.encode(configuration)

    XCTAssertEqual(SoftUnblockStrategyData.decode(encoded), configuration)
  }

  func testStrategyConfigurationFallsBackForMissingData() {
    let configuration = SoftUnblockStrategyData.decode(nil)

    XCTAssertEqual(
      configuration.accessDurationInMinutes,
      SoftUnblockStrategyData.defaultDurationInMinutes
    )
    XCTAssertEqual(
      configuration.maximumUnblockCount,
      SoftUnblockStrategyData.defaultMaximumUnblockCount
    )
    XCTAssertNil(configuration.allowanceResetIntervalInMinutes)
  }

  func testLifecycleRegistryBeginsSessionWithDefaultConfiguration() {
    SoftUnblockGrantStore.clearAll()
    defer { SoftUnblockGrantStore.clearAll() }

    let profileId = UUID()
    let sessionId = UUID().uuidString
    let startedAt = Date(timeIntervalSince1970: 1_000_000)
    let context = BlockingSessionLifecycleContext(
      strategyId: SoftUnblockSessionLifecycleHandler.nfcStrategyId,
      strategyData: nil,
      sessionId: sessionId,
      profileId: profileId,
      startedAt: startedAt
    )
    BlockingSessionLifecycleRegistry.sessionDidStart(context)

    let session = SoftUnblockGrantStore.currentSession(at: startedAt)
    XCTAssertEqual(session?.sessionId, sessionId)
    XCTAssertEqual(session?.profileId, profileId)
    XCTAssertEqual(
      session?.maximumUnblockCount,
      SoftUnblockStrategyData.defaultMaximumUnblockCount
    )
    XCTAssertEqual(session?.allowanceWindowStartedAt, startedAt)
    XCTAssertNil(session?.allowanceResetIntervalInMinutes)
  }

  func testLifecycleRegistryBeginsSessionWithSavedConfiguration() {
    SoftUnblockGrantStore.clearAll()
    defer { SoftUnblockGrantStore.clearAll() }

    let configuration = SoftUnblockStrategyData(
      accessDurationInMinutes: 30,
      maximumUnblockCount: 6,
      allowanceResetIntervalInMinutes: 720
    )
    let startedAt = Date(timeIntervalSince1970: 1_000_000)

    BlockingSessionLifecycleRegistry.sessionDidStart(
      BlockingSessionLifecycleContext(
        strategyId: SoftUnblockSessionLifecycleHandler.qrStrategyId,
        strategyData: SoftUnblockStrategyData.encode(configuration),
        sessionId: UUID().uuidString,
        profileId: UUID(),
        startedAt: startedAt
      )
    )

    let session = SoftUnblockGrantStore.currentSession(at: startedAt)
    XCTAssertEqual(session?.maximumUnblockCount, configuration.maximumUnblockCount)
    XCTAssertEqual(
      session?.allowanceResetIntervalInMinutes,
      configuration.allowanceResetIntervalInMinutes
    )
    XCTAssertEqual(
      session?.nextAllowanceResetAt,
      startedAt.addingTimeInterval(720 * 60)
    )
  }

  func testLifecycleRegistryClearsTemporaryAccessStateForAnotherStrategy() {
    SoftUnblockGrantStore.clearAll()
    defer { SoftUnblockGrantStore.clearAll() }

    BlockingSessionLifecycleRegistry.sessionDidStart(
      BlockingSessionLifecycleContext(
        strategyId: SoftUnblockSessionLifecycleHandler.nfcStrategyId,
        strategyData: nil,
        sessionId: UUID().uuidString,
        profileId: UUID(),
        startedAt: Date()
      )
    )
    XCTAssertNotNil(SoftUnblockGrantStore.activeSession)

    BlockingSessionLifecycleRegistry.sessionDidStart(
      BlockingSessionLifecycleContext(
        strategyId: ManualBlockingStrategy.id,
        strategyData: nil,
        sessionId: UUID().uuidString,
        profileId: UUID(),
        startedAt: Date()
      )
    )

    XCTAssertNil(SoftUnblockGrantStore.activeSession)
  }

  func testTemporaryAccessLifecycleHandlerEndsMatchingSession() {
    SoftUnblockGrantStore.clearAll()
    defer { SoftUnblockGrantStore.clearAll() }

    let sessionId = UUID().uuidString
    var stoppedSessionId: String?
    let context = BlockingSessionLifecycleContext(
      strategyId: SoftUnblockSessionLifecycleHandler.nfcStrategyId,
      strategyData: nil,
      sessionId: sessionId,
      profileId: UUID(),
      startedAt: Date()
    )
    let handler = SoftUnblockSessionLifecycleHandler(
      stopAllScheduledGrants: {},
      stopScheduledGrantsForSession: { stoppedSessionId = $0 }
    )
    handler.sessionDidStart(context)

    handler.sessionDidEnd(context)

    XCTAssertEqual(stoppedSessionId, sessionId)
    XCTAssertNil(SoftUnblockGrantStore.activeSession)
  }

  func testAllowanceDoesNotResetBeforeBoundary() {
    let start = Date(timeIntervalSince1970: 1_000_000)
    var session = makeSession(startedAt: start, resetMinutes: 360, usedResources: [appA, appA])

    XCTAssertFalse(
      session.resetAllowanceIfNeeded(at: start.addingTimeInterval((6 * 60 * 60) - 1))
    )
    XCTAssertEqual(session.usedResources, [appA, appA])
  }

  func testAllowanceResetsAtBoundary() {
    let start = Date(timeIntervalSince1970: 1_000_000)
    var session = makeSession(startedAt: start, resetMinutes: 360, usedResources: [appA, appA])
    let boundary = start.addingTimeInterval(6 * 60 * 60)

    XCTAssertTrue(session.resetAllowanceIfNeeded(at: boundary))
    XCTAssertEqual(session.usedResources, [])
    XCTAssertEqual(session.allowanceWindowStartedAt, boundary)
    XCTAssertEqual(session.nextAllowanceResetAt, boundary.addingTimeInterval(6 * 60 * 60))
  }

  func testAllowanceAdvancesAcrossMissedWindows() {
    let start = Date(timeIntervalSince1970: 1_000_000)
    var session = makeSession(startedAt: start, resetMinutes: 360, usedResources: [appA, appA])
    let currentDate = start.addingTimeInterval((19 * 60 * 60) + 10)

    XCTAssertTrue(session.resetAllowanceIfNeeded(at: currentDate))
    XCTAssertEqual(session.usedResources, [])
    XCTAssertEqual(
      session.allowanceWindowStartedAt,
      start.addingTimeInterval(18 * 60 * 60)
    )
    XCTAssertEqual(
      session.nextAllowanceResetAt,
      start.addingTimeInterval(24 * 60 * 60)
    )
  }

  func testNeverResetPreservesUsage() {
    let start = Date(timeIntervalSince1970: 1_000_000)
    var session = makeSession(startedAt: start, resetMinutes: nil, usedResources: [appA, appA])

    XCTAssertFalse(
      session.resetAllowanceIfNeeded(at: start.addingTimeInterval(48 * 60 * 60))
    )
    XCTAssertEqual(session.usedResources, [appA, appA])
  }

  func testRollbackOnlyMatchesCurrentAllowanceWindow() {
    let start = Date(timeIntervalSince1970: 1_000_000)
    var session = makeSession(startedAt: start, resetMinutes: 360, usedResources: [appA, appA])
    let resetBoundary = start.addingTimeInterval(6 * 60 * 60)
    session.resetAllowanceIfNeeded(at: resetBoundary)

    XCTAssertFalse(
      session.containsAllowanceUse(createdAt: resetBoundary.addingTimeInterval(-1))
    )
    XCTAssertTrue(
      session.containsAllowanceUse(createdAt: resetBoundary.addingTimeInterval(1))
    )
  }

  func testActivityIdentifiersParseWithoutEmbeddingResourceTokens() {
    let profileId = UUID()
    let sessionId = UUID().uuidString
    let grantId = UUID()
    let activityName = DeviceActivityName(
      rawValue:
        "\(SoftUnblockGrantScheduler.activityId):\(profileId.uuidString)|\(sessionId)|\(grantId.uuidString)"
    )

    XCTAssertEqual(
      SoftUnblockGrantScheduler.identifiers(from: activityName),
      SoftUnblockGrantScheduler.ActivityIdentifiers(
        profileId: profileId,
        sessionId: sessionId,
        grantId: grantId
      )
    )
  }

  func testActivityIdentifiersRejectMalformedNames() {
    let activityName = DeviceActivityName(
      rawValue: "\(SoftUnblockGrantScheduler.activityId):invalid"
    )

    XCTAssertNil(SoftUnblockGrantScheduler.identifiers(from: activityName))
  }

  func testGrantExpiresWhenIntervalEndsJustBeforeExpiry() throws {
    SoftUnblockGrantStore.clearAll()
    defer { SoftUnblockGrantStore.clearAll() }

    let profile = BlockedProfiles(name: "Work")
    let sessionId = UUID().uuidString
    SoftUnblockGrantStore.beginSession(
      sessionId: sessionId,
      profileId: profile.id,
      maximumUnblockCount: 3,
      allowanceResetIntervalInMinutes: nil,
      startedAt: Date().addingTimeInterval(-60 * 60)
    )
    let token = try JSONDecoder().decode(
      ApplicationToken.self, from: Data(#"{"data":"AAECAwQFBgcICQ=="}"#.utf8))
    // intervalEnd drops the fraction of a second, so the interval can end just before expiresAt.
    let expiresAt = Date().addingTimeInterval(0.5)
    let grant = SoftUnblockGrant(
      id: UUID(),
      sessionId: sessionId,
      profileId: profile.id,
      resource: .application(token),
      createdAt: expiresAt.addingTimeInterval(-15 * 60),
      expiresAt: expiresAt
    )
    XCTAssertTrue(SoftUnblockGrantStore.issue(grant))

    SoftUnblockGrantTimerActivity().stop(
      for: BlockedProfiles.getSnapshot(for: profile),
      activityName: DeviceActivityName(
        rawValue:
          "\(SoftUnblockGrantScheduler.activityId):\(profile.id.uuidString)|\(sessionId)|\(grant.id.uuidString)"
      )
    )

    XCTAssertNil(SoftUnblockGrantStore.grant(id: grant.id, sessionId: sessionId))
  }

  func testOpensAreCountedPerApp() throws {
    SoftUnblockGrantStore.clearAll()
    defer { SoftUnblockGrantStore.clearAll() }

    let profileId = UUID()
    let sessionId = UUID().uuidString
    let now = Date()
    SoftUnblockGrantStore.beginSession(
      sessionId: sessionId,
      profileId: profileId,
      maximumUnblockCount: 1,
      allowanceResetIntervalInMinutes: 10,
      startedAt: now
    )
    func grant(_ resource: SoftUnblockResource) -> SoftUnblockGrant {
      SoftUnblockGrant(
        id: UUID(), sessionId: sessionId, profileId: profileId, resource: resource,
        createdAt: now, expiresAt: now.addingTimeInterval(60))
    }

    XCTAssertTrue(SoftUnblockGrantStore.issue(grant(appA)))
    XCTAssertFalse(SoftUnblockGrantStore.issue(grant(appA)))
    XCTAssertTrue(SoftUnblockGrantStore.issue(grant(appB)))

    let session = try XCTUnwrap(SoftUnblockGrantStore.currentSession(at: now))
    XCTAssertEqual(session.remainingUnblockCount(for: appA), 0)
    XCTAssertEqual(session.remainingUnblockCount(for: appB), 0)
  }

  func testRollbackRestoresOnlyThatAppsOpen() {
    SoftUnblockGrantStore.clearAll()
    defer { SoftUnblockGrantStore.clearAll() }

    let profileId = UUID()
    let sessionId = UUID().uuidString
    let now = Date()
    SoftUnblockGrantStore.beginSession(
      sessionId: sessionId, profileId: profileId, maximumUnblockCount: 1,
      allowanceResetIntervalInMinutes: nil, startedAt: now)
    let grantA = SoftUnblockGrant(
      id: UUID(), sessionId: sessionId, profileId: profileId, resource: appA,
      createdAt: now, expiresAt: now.addingTimeInterval(60))
    let grantB = SoftUnblockGrant(
      id: UUID(), sessionId: sessionId, profileId: profileId, resource: appB,
      createdAt: now, expiresAt: now.addingTimeInterval(60))
    XCTAssertTrue(SoftUnblockGrantStore.issue(grantA))
    XCTAssertTrue(SoftUnblockGrantStore.issue(grantB))

    SoftUnblockGrantStore.rollbackIssuedGrant(id: grantA.id, sessionId: sessionId)

    XCTAssertEqual(SoftUnblockGrantStore.currentSession(at: now)?.usedResources, [appB])
  }

  func testMinuteResetInterval() {
    let start = Date(timeIntervalSince1970: 1_000_000)
    var session = makeSession(startedAt: start, resetMinutes: 10, usedResources: [appA])

    XCTAssertFalse(session.resetAllowanceIfNeeded(at: start.addingTimeInterval(10 * 60 - 1)))
    XCTAssertEqual(session.remainingUnblockCount(for: appA), 2)
    XCTAssertTrue(session.resetAllowanceIfNeeded(at: start.addingTimeInterval(10 * 60)))
    XCTAssertEqual(session.remainingUnblockCount(for: appA), 3)
    XCTAssertEqual(session.nextAllowanceResetAt, start.addingTimeInterval(20 * 60))
  }

  func testResetMustBeLongerThanOpenTime() {
    func normalized(open: Int, every reset: Int) -> Int? {
      SoftUnblockStrategyData.decode(
        SoftUnblockStrategyData.encode(
          SoftUnblockStrategyData(
            accessDurationInMinutes: open,
            maximumUnblockCount: 1,
            allowanceResetIntervalInMinutes: reset
          )
        )
      ).allowanceResetIntervalInMinutes
    }

    XCTAssertEqual(normalized(open: 1, every: 10), 10)
    XCTAssertEqual(normalized(open: 30, every: 10), 45)
    XCTAssertEqual(normalized(open: 10, every: 10), 15)
    XCTAssertEqual(normalized(open: 60, every: 60), 90)
  }

  func testLegacyHourSettingsDecodeAsMinutes() throws {
    let configuration = SoftUnblockStrategyData.decode(
      Data(
        #"{"accessDurationInMinutes":15,"maximumUnblockCount":3,"allowanceResetIntervalInHours":6}"#
          .utf8))
    XCTAssertEqual(configuration.allowanceResetIntervalInMinutes, 360)
    XCTAssertEqual(configuration.accessDurationInMinutes, 15)

    let legacySession = SoftUnblockSessionState(
      sessionId: "session", profileId: UUID(), maximumUnblockCount: 3,
      allowanceResetIntervalInMinutes: nil,
      allowanceWindowStartedAt: Date(timeIntervalSince1970: 1_000_000),
      nextAllowanceResetAt: Date(timeIntervalSince1970: 1_021_600), usedResources: [])
    var json = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(legacySession)) as? [String: Any])
    json["usedResources"] = nil
    json["allowanceResetIntervalInHours"] = 6
    json["usedUnblockCount"] = 2

    let session = try JSONDecoder().decode(
      SoftUnblockSessionState.self, from: JSONSerialization.data(withJSONObject: json))
    XCTAssertEqual(session.allowanceResetIntervalInMinutes, 360)
    XCTAssertEqual(session.usedResources, [])
    XCTAssertEqual(session.nextAllowanceResetAt, legacySession.nextAllowanceResetAt)
  }

  private let appA = SoftUnblockResource.application(
    try! JSONDecoder().decode(
      ApplicationToken.self, from: Data(#"{"data":"AAECAwQFBgcICQ=="}"#.utf8)))
  private let appB = SoftUnblockResource.application(
    try! JSONDecoder().decode(
      ApplicationToken.self, from: Data(#"{"data":"CQgHBgUEAwIBAA=="}"#.utf8)))

  private func makeSession(
    startedAt: Date,
    resetMinutes: Int?,
    usedResources: [SoftUnblockResource]
  ) -> SoftUnblockSessionState {
    SoftUnblockSessionState(
      sessionId: UUID().uuidString,
      profileId: UUID(),
      maximumUnblockCount: 3,
      allowanceResetIntervalInMinutes: resetMinutes,
      allowanceWindowStartedAt: startedAt,
      nextAllowanceResetAt: resetMinutes.map {
        startedAt.addingTimeInterval(TimeInterval($0 * 60))
      },
      usedResources: usedResources
    )
  }
}
