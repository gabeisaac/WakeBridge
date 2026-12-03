import SwiftUI
import WakeBridgeCore

struct StatusDot: View {
    var phase: DevicePhase

    var body: some View {
        ZStack {
            if phase.isWorking {
                ProgressView()
                    .controlSize(.small)
                    .tint(.orange)
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityLabel(phase.accessibilityLabel)
    }

    private var color: Color {
        switch phase {
        case .unknown:
            return Color(nsColor: .systemGray)
        case .working:
            return .orange
        case .online:
            return Color(nsColor: .systemGreen)
        case .failed:
            return Color(nsColor: .systemRed)
        case .stopped:
            return Color(nsColor: .systemGray)
        }
    }
}
