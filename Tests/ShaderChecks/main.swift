import Three
import IsomerMetal

// Compile the exact library used by the app. The browser smoke test also
// validates the emitted WGSL against the WebGPU implementation.
let translator = try MSLTranslator(source: RenderProbe.shader)
for entry in ["probeVertex", "probeFragment"] {
    _ = try translator.translate(entryPoint: entry, to: .wgsl)
    print("Translated \(entry) to WGSL")
}

let mesh = try MSLTranslator(source: Renderer.shader)
for entry in ["meshVertex", "meshFragment", "basicVertex", "basicFragment", "shadowVertex", "shadowLambertFragment"] {
    _ = try mesh.translate(entryPoint: entry, to: .wgsl)
    print("Translated \(entry) to WGSL")
}
