import SwiftUI

struct SleepDetailView: View {
    let summary: SleepSummary

    private var visibleStages: [SleepStage] {
        SleepStage.allCases.filter { summary.duration(for: $0) > 0 }
    }

    var body: some View {
        List {
            Section("Sleep session") {
                LabeledContent("Asleep", value: formattedDuration(summary.asleepDuration))
                if let inBedDuration = summary.inBedDuration {
                    LabeledContent("Time in bed", value: formattedDuration(inBedDuration))
                } else {
                    LabeledContent("Session window", value: formattedDuration(summary.sessionDuration))
                }
                if summary.awakeDuration > 0 {
                    LabeledContent("Awake", value: formattedDuration(summary.awakeDuration))
                }
                LabeledContent("Started", value: summary.startDate.formatted(date: .omitted, time: .shortened))
                LabeledContent("Ended", value: summary.endDate.formatted(date: .omitted, time: .shortened))
            }

            if !summary.segments.isEmpty {
                Section("Timeline") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(summary.startDate.formatted(date: .omitted, time: .shortened))
                            Spacer()
                            Text(summary.endDate.formatted(date: .omitted, time: .shortened))
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        sleepTimeline

                        ForEach(visibleStages) { stage in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(color(for: stage))
                                    .frame(width: 8, height: 8)
                                Text(stage.rawValue)
                                Spacer()
                                Text(formattedDuration(summary.duration(for: stage)))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                Text("Sleep stages are supplied by the devices and apps that wrote to Apple Health. Some sources provide total sleep only, so stage details may be incomplete.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("About this data")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Sleep details")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var sleepTimeline: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)
                ForEach(summary.segments) { segment in
                    let total = max(summary.sessionDuration, 1)
                    let width = geometry.size.width * segment.duration / total
                    let offset = geometry.size.width * segment.startDate.timeIntervalSince(summary.startDate) / total
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(color(for: segment.stage))
                        .frame(width: max(width, 2), height: 22)
                        .offset(x: offset)
                }
            }
        }
        .frame(height: 22)
        .accessibilityLabel("Sleep stage timeline")
    }

    private func formattedDuration(_ duration: TimeInterval) -> String {
        let minutes = max(0, Int(duration / 60))
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 { return "\(remainder) min" }
        return remainder == 0 ? "\(hours) hr" : "\(hours) hr \(remainder) min"
    }

    private func color(for stage: SleepStage) -> Color {
        switch stage {
        case .core: PulsePalette.mint
        case .deep: .indigo
        case .rem: .purple
        case .awake: PulsePalette.coral
        case .unspecified: .gray
        case .inBed: .gray.opacity(0.35)
        }
    }
}
