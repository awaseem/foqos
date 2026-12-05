import Foundation
import SwiftData

enum DataExportSortDirection: Hashable {
  case ascending
  case descending
}

enum DataExportTimeZone: Hashable {
  case utc
  case local
}

enum DataExportContent: String, Hashable {
  case sessions
  case breaks
}

struct DataExporter {
  static func exportSessionsCSV(
    forProfileIDs profileIDs: [UUID],
    in context: ModelContext,
    sortDirection: DataExportSortDirection = .ascending,
    timeZone: DataExportTimeZone = .utc,
    content: DataExportContent = .sessions
  ) throws -> String {
    let order: SortOrder = (sortDirection == .ascending) ? .forward : .reverse
    let descriptor = FetchDescriptor<BlockedProfileSession>(
      predicate: #Predicate { session in
        profileIDs.contains(session.blockedProfile.id)
      },
      sortBy: [SortDescriptor(\.startTime, order: order)]
    )
    let sessions = profileIDs.isEmpty ? [] : try context.fetch(descriptor)
    let dateFormatter = makeISO8601Formatter(timeZone: timeZone)

    func timestamp(_ date: Date?) -> String {
      date.map { dateFormatter.string(from: $0) } ?? ""
    }

    var rows: [[String]]
    switch content {
    case .sessions:
      rows = [
        [
          "session_id", "profile_name", "start_time", "end_time", "break_start_time",
          "break_end_time", "break_count", "total_break_seconds",
        ]
      ]
      for session in sessions {
        let breaks = recordedBreaks(for: session)
        let breakCount = session.previousBreaks == nil ? "" : String(breaks.count)
        let totalBreakDuration =
          session.previousBreaks == nil
          ? session.totalBreakDuration
          : breaks.reduce(0) { $0 + (breakDuration(from: $1.start, to: $1.end) ?? 0) }
        rows.append([
          session.id, session.blockedProfile.name, timestamp(session.startTime),
          timestamp(session.endTime), timestamp(session.breakStartTime),
          timestamp(session.breakEndTime), breakCount, String(totalBreakDuration),
        ])
      }
    case .breaks:
      rows = [
        ["session_id", "profile_name", "break_start_time", "break_end_time", "duration_seconds"]
      ]
      for session in sessions {
        let breaks = recordedBreaks(for: session)
        let sortedBreaks = sortDirection == .ascending ? breaks : Array(breaks.reversed())
        for (start, end) in sortedBreaks {
          let duration = breakDuration(from: start, to: end).map { String($0) } ?? ""
          rows.append([
            session.id, session.blockedProfile.name, timestamp(start), timestamp(end), duration,
          ])
        }
      }
    }

    return rows.map { $0.map(escapeCSVField).joined(separator: ",") }.joined(separator: "\n")
  }

  private static func recordedBreaks(for session: BlockedProfileSession)
    -> [(start: Date, end: Date?)]
  {
    var breaks = (session.previousBreaks ?? []).map { ($0.startTime, Optional($0.endTime)) }
    if let start = session.breakStartTime {
      breaks.append((start, session.breakEndTime ?? session.endTime))
    }
    return breaks
  }

  private static func breakDuration(from start: Date, to end: Date?) -> TimeInterval? {
    end.map { max(0, $0.timeIntervalSince(start)) }
  }

  private static func escapeCSVField(_ field: String) -> String {
    if field.contains(",") || field.contains("\"") || field.contains(where: \.isNewline) {
      let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
      return "\"\(escaped)\""
    }
    return field
  }

  private static func makeISO8601Formatter(timeZone: DataExportTimeZone) -> ISO8601DateFormatter {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    switch timeZone {
    case .utc:
      formatter.timeZone = TimeZone(secondsFromGMT: 0)
    case .local:
      formatter.timeZone = .current
    }
    return formatter
  }
}
