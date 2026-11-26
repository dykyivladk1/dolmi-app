import MetalKit
import SwiftUI

/// The living orb that starts and stops the session. It breathes, speeds up while searching, deforms with the voice
/// and turns gold while the user speaks. Without Metal, or with "Reduce Motion" on, a simple still orb is shown.
struct OrbView: View {
    var level: Float
    var searching: Bool
    var gold: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if let graphics = OrbGraphics.shared, !reduceMotion {
            LiquidOrb(graphics: graphics, level: level, searching: searching, gold: gold,
                      paused: scenePhase != .active)
        } else {
            simple
        }
    }

    private var simple: some View {
        let colours: [Color] = gold ? [Theme.gold, Theme.ember, Theme.night] : [Theme.cyan, Theme.blue, Theme.violet]
        return Circle()
            .fill(RadialGradient(colors: colours, center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 140))
            .scaleEffect(0.72 + 0.16 * CGFloat(level))
            .opacity(searching ? 0.65 : 1)
    }
}

/// The compiled shader, made once. `nil` if this device cannot draw it.
private final class OrbGraphics {
    static let shared = OrbGraphics()

    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try device.makeLibrary(source: OrbShader.source, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "orbVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "orbFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            print("orb shader: \(error)")
            return nil
        }
        self.device = device
        self.queue = queue
    }
}

private struct LiquidOrb: UIViewRepresentable {
    let graphics: OrbGraphics
    let level: Float
    let searching: Bool
    let gold: Bool
    let paused: Bool

    func makeCoordinator() -> OrbRenderer { OrbRenderer(graphics: graphics) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: graphics.device)
        view.delegate = context.coordinator
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false      // the button around it takes the taps
        view.preferredFramesPerSecond = 60
        view.contentScaleFactor = 2                // the soft shape needs no more, and it saves battery
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.level = Double(level)
        context.coordinator.searching = searching
        context.coordinator.gold = gold
        view.isPaused = paused
    }
}

/// Draws the frames and smooths the inputs between them, so the orb never jumps.
private final class OrbRenderer: NSObject, MTKViewDelegate {
    /// Same layout as `OrbUniforms` in the shader.
    private struct Uniforms {
        var size: SIMD2<Float>
        var time: Float
        var level: Float
        var gold: Float
        var energy: Float
    }

    var level = 0.0
    var searching = false
    var gold = false

    private let graphics: OrbGraphics
    private var phase = 0.0
    private var shownLevel = 0.0
    private var shownGold = 0.0
    private var energy = 0.0
    private var last: CFTimeInterval?

    init(graphics: OrbGraphics) {
        self.graphics = graphics
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let passed = min(0.1, max(0, last.map { now - $0 } ?? 0))
        last = now
        // The voice makes it swell at once and settle slowly.
        shownLevel += (level - shownLevel) * min(1, passed * (level > shownLevel ? 16 : 5))
        shownGold += ((gold ? 1 : 0) - shownGold) * min(1, passed * 3.5)
        energy += ((searching ? 1 : 0) - energy) * min(1, passed * 3)
        phase += passed * (1 + 2.8 * energy + 0.8 * shownLevel)

        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let command = graphics.queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        var uniforms = Uniforms(size: SIMD2(Float(view.drawableSize.width), Float(view.drawableSize.height)),
                                time: Float(phase), level: Float(shownLevel), gold: Float(shownGold),
                                energy: Float(energy))
        encoder.setRenderPipelineState(graphics.pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
    }
}
