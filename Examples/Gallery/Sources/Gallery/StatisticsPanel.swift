import SwiftUI

/// Refresh the readout once a second, only while the panel is open.
struct StatisticsPanel: View {
    let scene: GalleryScene
    var obscured = false
    @State private var expanded = false
    @State private var reading: FrameMeter.Reading?

    private var background: Color { Color(red: 0.10, green: 0.10, blue: 0.14).opacity(0.94) }

    private func ms(_ value: Double) -> String {
        String(Double((value * 10).rounded()) / 10) + " ms"
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            Button(action: { expanded.toggle() }) {
                Text("FPS")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(expanded ? .black : .white)
                    .frame(width: 46, height: 44)
                    .background(RoundedRectangle(cornerRadius: 22)
                        .fill(expanded ? Color(red: 0.67, green: 0.91, blue: 0.94) : background))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(expanded ? "Hide statistics" : "Show statistics"))
            if expanded && !obscured {
                VStack(alignment: .leading, spacing: 5) {
                    if let reading {
                        Text("\(reading.fps) FPS")
                            .font(.system(size: 18, weight: .bold, design: .monospaced))
                        Text("Median  " + ms(reading.medianMS))
                        Text("P95     " + ms(reading.p95MS))
                        Text(reading.draws == 1 ? "1 draw" : "\(reading.draws) draws")
                        Text("\(reading.width) × \(reading.height)")
                    } else { Text("Sampling…") }
                }
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundColor(.white)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 16).fill(background))
                .task(id: scene.demo) {
                    let meter = FrameMeter()
                    scene.meter = meter
                    reading = nil
                    defer { if scene.meter === meter { scene.meter = nil } }
                    while !Task.isCancelled {
                        do { try await Task.sleep(nanoseconds: 1_000_000_000) }
                        catch { return }
                        reading = meter.read()
                    }
                }
            }
        }
        .padding(12)
    }
}
