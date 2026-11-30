import Foundation

struct SoftUnblockStrategyData: Codable, Equatable {
  static let defaultDurationInMinutes = 15
  static let defaultMaximumUnblockCount = 3
  static let defaultAllowanceResetIntervalInMinutes: Int? = nil
  static let defaultEnabledAllowanceResetIntervalInMinutes = 360
  static let durationRange = 1...60
  static let unblockCountRange = SoftUnblockSessionState.maximumUnblockCountRange
  static let allowanceResetIntervalRangeInMinutes =
    SoftUnblockSessionState.allowanceResetIntervalRangeInMinutes
  static let resetIntervalPresetsInMinutes = [
    5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240, 360, 480, 720, 1440,
  ]

  var accessDurationInMinutes: Int
  var maximumUnblockCount: Int
  var allowanceResetIntervalInMinutes: Int?

  static func decode(_ data: Data?) -> SoftUnblockStrategyData {
    guard let data,
      let configuration = try? JSONDecoder().decode(SoftUnblockStrategyData.self, from: data)
    else {
      return SoftUnblockStrategyData(
        accessDurationInMinutes: defaultDurationInMinutes,
        maximumUnblockCount: defaultMaximumUnblockCount,
        allowanceResetIntervalInMinutes: defaultAllowanceResetIntervalInMinutes
      )
    }

    return configuration.normalized
  }

  static func encode(_ configuration: SoftUnblockStrategyData) -> Data? {
    try? JSONEncoder().encode(configuration.normalized)
  }

  /// Reset intervals that are longer than the open time; shorter ones would keep apps always open.
  static func resetIntervalPresets(
    longerThan accessDurationInMinutes: Int
  ) -> [Int] {
    resetIntervalPresetsInMinutes.filter { $0 > accessDurationInMinutes }
  }

  private var normalized: SoftUnblockStrategyData {
    let duration = min(
      max(accessDurationInMinutes, Self.durationRange.lowerBound),
      Self.durationRange.upperBound
    )

    return SoftUnblockStrategyData(
      accessDurationInMinutes: duration,
      maximumUnblockCount: min(
        max(maximumUnblockCount, Self.unblockCountRange.lowerBound),
        Self.unblockCountRange.upperBound
      ),
      allowanceResetIntervalInMinutes: allowanceResetIntervalInMinutes.flatMap { interval in
        guard Self.allowanceResetIntervalRangeInMinutes.contains(interval) else { return nil }
        return interval > duration
          ? interval : Self.resetIntervalPresets(longerThan: duration).first
      }
    )
  }
}

extension SoftUnblockStrategyData {
  private enum LegacyCodingKeys: String, CodingKey {
    case allowanceResetIntervalInHours
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let legacyContainer = try decoder.container(keyedBy: LegacyCodingKeys.self)
    accessDurationInMinutes = try container.decode(Int.self, forKey: .accessDurationInMinutes)
    maximumUnblockCount = try container.decode(Int.self, forKey: .maximumUnblockCount)
    // Settings saved before minute resets stored the interval in hours.
    allowanceResetIntervalInMinutes =
      try container.decodeIfPresent(Int.self, forKey: .allowanceResetIntervalInMinutes)
      ?? legacyContainer.decodeIfPresent(Int.self, forKey: .allowanceResetIntervalInHours)
      .map { $0 * 60 }
  }
}
