import Foundation
import ManagedSettings

enum SoftUnblockResource: Codable, Equatable {
  case application(ApplicationToken)
  case category(ActivityCategoryToken)

  var applicationToken: ApplicationToken? {
    guard case .application(let token) = self else { return nil }
    return token
  }

  var categoryToken: ActivityCategoryToken? {
    guard case .category(let token) = self else { return nil }
    return token
  }
}

struct SoftUnblockGrant: Codable, Equatable, Identifiable {
  let id: UUID
  let sessionId: String
  let profileId: UUID
  let resource: SoftUnblockResource
  let createdAt: Date
  let expiresAt: Date

  func isExpired(at date: Date = Date()) -> Bool {
    expiresAt <= date
  }
}

struct SoftUnblockSessionState: Codable, Equatable {
  static let maximumUnblockCountRange = 1...10
  static let allowanceResetIntervalRangeInMinutes = 1...1440

  let sessionId: String
  let profileId: UUID
  let maximumUnblockCount: Int
  let allowanceResetIntervalInMinutes: Int?
  var allowanceWindowStartedAt: Date
  var nextAllowanceResetAt: Date?
  /// One entry per open in the current window, so each app or category has its own allowance.
  var usedResources: [SoftUnblockResource]

  func remainingUnblockCount(for resource: SoftUnblockResource) -> Int {
    max(maximumUnblockCount - usedResources.filter { $0 == resource }.count, 0)
  }

  @discardableResult
  mutating func resetAllowanceIfNeeded(at date: Date) -> Bool {
    guard let allowanceResetIntervalInMinutes,
      let nextAllowanceResetAt,
      date >= nextAllowanceResetAt
    else {
      return false
    }

    let interval = TimeInterval(allowanceResetIntervalInMinutes * 60)
    let elapsedIntervals = Int(date.timeIntervalSince(nextAllowanceResetAt) / interval) + 1
    allowanceWindowStartedAt = nextAllowanceResetAt.addingTimeInterval(
      TimeInterval(elapsedIntervals - 1) * interval
    )
    self.nextAllowanceResetAt = nextAllowanceResetAt.addingTimeInterval(
      TimeInterval(elapsedIntervals) * interval
    )
    usedResources = []
    return true
  }

  func containsAllowanceUse(createdAt date: Date) -> Bool {
    guard date >= allowanceWindowStartedAt else { return false }
    guard let nextAllowanceResetAt else { return true }
    return date < nextAllowanceResetAt
  }
}

extension SoftUnblockSessionState {
  private enum LegacyCodingKeys: String, CodingKey {
    case allowanceResetIntervalInHours
  }

  // Sessions can outlive an app update, so state saved by older builds must still decode.
  // Otherwise expiring grants would no longer find their session and apps would stay unblocked.
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let legacyContainer = try decoder.container(keyedBy: LegacyCodingKeys.self)
    sessionId = try container.decode(String.self, forKey: .sessionId)
    profileId = try container.decode(UUID.self, forKey: .profileId)
    maximumUnblockCount = try container.decode(Int.self, forKey: .maximumUnblockCount)
    allowanceResetIntervalInMinutes =
      try container.decodeIfPresent(Int.self, forKey: .allowanceResetIntervalInMinutes)
      ?? legacyContainer.decodeIfPresent(Int.self, forKey: .allowanceResetIntervalInHours)
      .map { $0 * 60 }
    allowanceWindowStartedAt = try container.decode(Date.self, forKey: .allowanceWindowStartedAt)
    nextAllowanceResetAt = try container.decodeIfPresent(Date.self, forKey: .nextAllowanceResetAt)
    usedResources =
      try container.decodeIfPresent([SoftUnblockResource].self, forKey: .usedResources) ?? []
  }
}
