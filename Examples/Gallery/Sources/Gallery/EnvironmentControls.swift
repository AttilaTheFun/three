import SwiftUI

struct EnvironmentControls: View {
    let demo: EnvironmentDemo
    @State private var expanded = false
    @State private var lighting = EnvironmentDemo.Lighting.venice
    @State private var request = 0
    @State private var failed = false
    @State private var roughness = 0.1
    @State private var metalness = 1.0
    @State private var exposure = 1.0

    private func adjustment(_ name: String, value: Binding<Double>, max: Double = 1,
                            set: @escaping (Float) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(name).frame(width: 84, alignment: .leading)
            Slider(value: Binding(get: { value.wrappedValue }, set: { number in
                value.wrappedValue = number
                set(Float(number))
            }), in: 0...max)
            .accessibilityLabel(Text(name))
            .frame(width: 126, height: 36)
            Text(String((value.wrappedValue * 100).rounded() / 100))
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 40, alignment: .trailing)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if expanded {
                adjustment("Metalness", value: $metalness) { demo.material.metalness = $0 }
                adjustment("Roughness", value: $roughness) { demo.material.roughness = $0 }
                adjustment("Exposure", value: $exposure, max: 2) { demo.exposure = $0 }
            }
            HStack(spacing: 0) {
                Button(action: {
                    if !failed { lighting = lighting.next }
                    request += 1
                }) {
                    Text(failed ? "Retry" : lighting.title)
                        .frame(width: 94, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(failed ? "Retry environment" : "Change environment"))
                .task(id: request) {
                    failed = false
                    do { try await demo.select(lighting) }
                    catch { if !Task.isCancelled { failed = true } }
                }
                galleryControl("slider.horizontal.3", expanded ? "Hide material" : "Edit material") {
                    expanded.toggle()
                }
                PlaybackButton { demo.paused = $0 }
                galleryControl("arrow.counterclockwise", "Reset view") { demo.resetView() }
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundColor(.white)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.10, green: 0.10, blue: 0.14).opacity(0.94)))
        .padding(.bottom, 12)
    }
}
