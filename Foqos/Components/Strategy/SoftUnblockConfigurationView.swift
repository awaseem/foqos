import SwiftUI

struct SoftUnblockConfigurationView: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var themeManager: ThemeManager

  let profileName: String
  let actionTitle: String
  let onStart: (SoftUnblockStrategyData) -> Void

  @State private var maximumUnblockCount: Int
  @State private var accessDurationInMinutes: Int
  @State private var allowanceResetIntervalInMinutes: Int?
  @State private var lastAllowanceResetIntervalInMinutes: Int

  init(
    profileName: String,
    initialConfiguration: SoftUnblockStrategyData,
    actionTitle: String = "Start Blocking",
    onStart: @escaping (SoftUnblockStrategyData) -> Void
  ) {
    self.profileName = profileName
    self.actionTitle = actionTitle
    self.onStart = onStart
    _maximumUnblockCount = State(initialValue: initialConfiguration.maximumUnblockCount)
    _accessDurationInMinutes = State(
      initialValue: initialConfiguration.accessDurationInMinutes
    )
    _allowanceResetIntervalInMinutes = State(
      initialValue: initialConfiguration.allowanceResetIntervalInMinutes
    )
    _lastAllowanceResetIntervalInMinutes = State(
      initialValue: initialConfiguration.allowanceResetIntervalInMinutes
        ?? SoftUnblockStrategyData.defaultEnabledAllowanceResetIntervalInMinutes
    )
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        ScrollView {
          VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 8) {
              Text("Temporary Access")
                .font(.title2.bold())

              Text("Choose how many times each blocked app can open, and for how long.")
                .font(.callout)
                .foregroundColor(.secondary)
            }

            VStack(alignment: .leading, spacing: 12) {
              Text("Allowed Opens")
                .font(.headline)

              Text("Each app or category gets its own opens. Opening one uses one of its opens.")
                .font(.caption)
                .foregroundColor(.secondary)

              Stepper(
                value: $maximumUnblockCount,
                in: SoftUnblockStrategyData.unblockCountRange
              ) {
                HStack(alignment: .firstTextBaseline) {
                  Text("\(maximumUnblockCount)")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())

                  Text(maximumUnblockCount == 1 ? "open" : "opens")
                    .foregroundColor(.secondary)
                }
              }
              .sensoryFeedback(.selection, trigger: maximumUnblockCount)
            }

            VStack(alignment: .leading, spacing: 12) {
              Text("Open Time")
                .font(.headline)

              Text(formattedDuration)
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .contentTransition(.numericText())

              Slider(
                value: durationBinding,
                in: Double(
                  SoftUnblockStrategyData.durationRange.lowerBound)...Double(
                    SoftUnblockStrategyData.durationRange.upperBound),
                step: 1
              )
              .tint(themeManager.themeColor)
              .sensoryFeedback(.selection, trigger: accessDurationInMinutes)
              .accessibilityValue(formattedDuration)

              HStack {
                Text("1m")
                Spacer()
                Text("1h")
              }
              .font(.caption2)
              .foregroundColor(.secondary)
            }

            VStack(alignment: .leading, spacing: 12) {
              HStack {
                Text("Reset Opens")
                  .font(.headline)

                Spacer()

                Toggle("Reset Opens", isOn: resetEnabledBinding)
                  .labelsHidden()
                  .tint(themeManager.themeColor)
              }

              Text(resetDescription)
                .font(.caption)
                .foregroundColor(.secondary)

              if allowanceResetIntervalInMinutes != nil {
                Text(formattedResetInterval)
                  .font(.system(size: 40, weight: .bold, design: .rounded))
                  .contentTransition(.numericText())

                Slider(
                  value: resetIntervalBinding,
                  in: 0...Double(resetIntervalPresets.count - 1),
                  step: 1
                )
                .tint(themeManager.themeColor)
                .sensoryFeedback(.selection, trigger: allowanceResetIntervalInMinutes)
                .accessibilityValue(formattedResetInterval)

                HStack {
                  Text(Self.shortDuration(resetIntervalPresets.first ?? 0))
                  Spacer()
                  Text(Self.shortDuration(resetIntervalPresets.last ?? 0))
                }
                .font(.caption2)
                .foregroundColor(.secondary)
              }
            }
          }
          .padding(.horizontal, 24)
          .padding(.top, 24)
          .padding(.bottom, 16)
        }

        startButton
          .padding(.horizontal, 24)
          .padding(.top, 12)
          .padding(.bottom, 16)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .onChange(of: accessDurationInMinutes) {
        // The reset must stay longer than the open time, or apps would never lock.
        guard lastAllowanceResetIntervalInMinutes <= accessDurationInMinutes,
          let interval = resetIntervalPresets.first
        else { return }
        lastAllowanceResetIntervalInMinutes = interval
        if allowanceResetIntervalInMinutes != nil {
          allowanceResetIntervalInMinutes = interval
        }
      }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button(action: { dismiss() }) {
            Image(systemName: "xmark")
          }
          .accessibilityLabel("Cancel")
        }
      }
    }
  }

  private var startButton: some View {
    ActionButton(
      title: actionTitle,
      backgroundColor: themeManager.themeColor,
      iconName: "checkmark.circle.fill"
    ) {
      onStart(
        SoftUnblockStrategyData(
          accessDurationInMinutes: accessDurationInMinutes,
          maximumUnblockCount: maximumUnblockCount,
          allowanceResetIntervalInMinutes: allowanceResetIntervalInMinutes
        )
      )
      dismiss()
    }
  }

  private var durationBinding: Binding<Double> {
    Binding(
      get: { Double(accessDurationInMinutes) },
      set: { accessDurationInMinutes = Int($0) }
    )
  }

  private var resetEnabledBinding: Binding<Bool> {
    Binding(
      get: { allowanceResetIntervalInMinutes != nil },
      set: { isEnabled in
        allowanceResetIntervalInMinutes = isEnabled ? lastAllowanceResetIntervalInMinutes : nil
      }
    )
  }

  private var resetIntervalPresets: [Int] {
    SoftUnblockStrategyData.resetIntervalPresets(longerThan: accessDurationInMinutes)
  }

  private var resetIntervalBinding: Binding<Double> {
    Binding(
      get: {
        let interval = allowanceResetIntervalInMinutes ?? lastAllowanceResetIntervalInMinutes
        // Values saved before presets existed snap to the next preset up.
        let index = resetIntervalPresets.firstIndex { $0 >= interval }
        return Double(index ?? resetIntervalPresets.count - 1)
      },
      set: { value in
        let interval = resetIntervalPresets[Int(value)]
        allowanceResetIntervalInMinutes = interval
        lastAllowanceResetIntervalInMinutes = interval
      }
    )
  }

  private var formattedDuration: String {
    Self.formattedDuration(accessDurationInMinutes)
  }

  private var formattedResetInterval: String {
    Self.formattedDuration(allowanceResetIntervalInMinutes ?? lastAllowanceResetIntervalInMinutes)
  }

  private var resetDescription: String {
    guard allowanceResetIntervalInMinutes != nil else {
      return "Your opens do not reset during this session."
    }

    return "Each app gets its opens back every \(formattedResetInterval)."
  }

  private static func formattedDuration(_ minutes: Int) -> String {
    Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
  }

  private static func shortDuration(_ minutes: Int) -> String {
    Duration.seconds(minutes * 60).formatted(
      .units(allowed: [.hours, .minutes], width: .narrow))
  }
}

#Preview {
  SoftUnblockConfigurationView(
    profileName: "Deep Work",
    initialConfiguration: SoftUnblockStrategyData(
      accessDurationInMinutes: 15,
      maximumUnblockCount: 3,
      allowanceResetIntervalInMinutes: 360
    ),
    onStart: { _ in }
  )
  .environmentObject(ThemeManager.shared)
}
