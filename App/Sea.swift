import CoreMotion
import MetalKit
import SwiftUI

/// 交给显卡的参数，顺序和 Sea.metal 里的一样。
private struct SeaInput {
    var size: SIMD2<Float>
    var sun: SIMD2<Float>
    var scale: Float
    var time: Float
    var surface: Float
    var tilt: Float
    var eye: Float
    var night: Float
    var dusk: Float
    var shine: Float
    var cloud: Float
    var rain: Float
    var snow: Float
    var fog: Float
    var flash: Float
    var bolt: Float
}

/// 画海要用的显卡工具，整个 App 只准备一次。
private struct SeaTools {
    let queue: any MTLCommandQueue
    let waveStep: any MTLRenderPipelineState
    let lightStep: any MTLRenderPipelineState
    let seaStep: any MTLRenderPipelineState
    /// 这一刻水面的高低，和水面聚出来的光。
    let waves: any MTLTexture
    let light: any MTLTexture

    init?(device: (any MTLDevice)?) {
        guard let device, let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary() else { return nil }

        func step(_ name: String, _ format: MTLPixelFormat) -> (any MTLRenderPipelineState)? {
            let description = MTLRenderPipelineDescriptor()
            description.vertexFunction = library.makeFunction(name: "seaVertex")
            description.fragmentFunction = library.makeFunction(name: name)
            description.colorAttachments[0].pixelFormat = format
            return try? device.makeRenderPipelineState(descriptor: description)
        }
        func picture(_ size: Int, _ format: MTLPixelFormat) -> (any MTLTexture)? {
            let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: size, height: size, mipmapped: true)
            description.usage = [.renderTarget, .shaderRead]
            description.storageMode = .private
            return device.makeTexture(descriptor: description)
        }
        guard let waveStep = step("waveMap", .rgba16Float), let lightStep = step("lightMap", .r16Float),
              let seaStep = step("seaFragment", .bgra8Unorm),
              let waves = picture(256, .rgba16Float), let light = picture(512, .r16Float) else { return nil }
        self.queue = queue
        self.waveStep = waveStep
        self.lightStep = lightStep
        self.seaStep = seaStep
        self.waves = waves
        self.light = light
    }

    /// 画满一张图，再缩出几张小的，远处的水要用。
    func fill(_ picture: any MTLTexture, using step: any MTLRenderPipelineState, in buffer: any MTLCommandBuffer,
              prepare: (any MTLRenderCommandEncoder) -> Void) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = picture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(step)
        prepare(encoder)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        guard let shrink = buffer.makeBlitCommandEncoder() else { return }
        shrink.generateMipmaps(for: picture)
        shrink.endEncoding()
    }
}

/// 手机往哪边歪。画水的时候才读，不画就关掉省电。
@MainActor
private final class Tilt {
    static let shared = Tilt()
    private let motion = CMMotionManager()
    private var latest = Reading()

    struct Reading {
        /// 水面应该转到的角度。
        var angle = 0.0
        /// 手机往后仰了多少。还没有数据时是 nil。
        var lean: Double?
        /// 手机正在往上还是往下加速。
        var push = 0.0
    }

    var now: Reading {
        #if DEBUG
        let fixed = UserDefaults.standard.double(forKey: "tilt") * .pi / 180
        if fixed != 0 { return Reading(angle: WaterSurface.levelAngle(gravityX: sin(fixed), gravityY: -cos(fixed))) }
        #endif
        if motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive {
            motion.deviceMotionUpdateInterval = 1 / 100
            motion.startDeviceMotionUpdates()
        }
        // 感应器刚打开时还没有数据，先用上一次的。
        if let now = motion.deviceMotion {
            // 猛地往右一推，水会涌到左边。
            latest = Reading(
                angle: WaterSurface.levelAngle(gravityX: now.gravity.x - now.userAcceleration.x * 0.6, gravityY: now.gravity.y),
                lean: WaterSurface.leanAngle(gravityX: now.gravity.x, gravityY: now.gravity.y, gravityZ: now.gravity.z),
                push: now.userAcceleration.y)
        }
        return latest
    }

    func stop() { motion.stopDeviceMotionUpdates() }
}

/// 一片海：记着水面现在的样子，并负责每一帧怎么画。
@MainActor
final class Sea: NSObject, MTKViewDelegate {
    /// 页面往下滚了多少。水面跟着往上走，像潜进水里。
    var scroll: CGFloat = 0 {
        didSet {
            guard scroll != oldValue else { return }
            lastTouched = CACurrentMediaTime()
            // 海停着的时候也要跟着页面走。
            if !isMoving { view?.draw() }
        }
    }

    fileprivate static let device = MTLCreateSystemDefaultDevice()
    private static let tools = SeaTools(device: device)
    private static let ocean = OceanWaves()
    fileprivate weak var view: MTKView?

    private var water = WaterSurface()
    private var target: CGFloat = 0
    /// 水面现在的高度。第一次画之前是 nil。
    private var surface: CGFloat?
    private var skyTarget = SeaSky()
    /// 现在画出来的天空，慢慢变成 skyTarget。第一次画之前是 nil。
    private var sky: SeaSky?
    private var lightning = Lightning()
    private var isMoving = false
    private var lastFrame: CFTimeInterval?
    private var lastTouched = CACurrentMediaTime()

    /// 点一下水面，溅起水花。place 是 0...1。
    func splash(at place: Double) {
        water.splash(at: place)
        lastTouched = CACurrentMediaTime()
    }

    fileprivate func update(surface: CGFloat, sky: SeaSky, isMoving: Bool) {
        target = surface
        skyTarget = sky
        if !isMoving {
            lastFrame = nil
            water.forgetUsualLean()
            Tilt.shared.stop()
        }
        self.isMoving = isMoving
    }

    /// 从上一帧走到这一帧。
    private func advance(height: CGFloat) {
        guard isMoving else {
            // 不动的时候直接画最后的样子。
            surface = target
            sky = skyTarget
            #if DEBUG
            if water.time == 0 {
                let options = UserDefaults.standard
                // 命令行里写不了负数，所以分成两个。
                let lean = (options.double(forKey: "lean") - options.double(forKey: "leanForward")) * .pi / 180
                for frame in 0..<600 {
                    water.step(1 / 60, toward: Tilt.shared.now.angle, lean: frame < 500 ? 0 : lean)
                    // 雷雨的截图停在闪电正亮的时候。
                    if lightning.flash < 0.6 { lightning.step(1 / 60, storm: skyTarget.storm) }
                }
            }
            #endif
            return
        }
        let now = CACurrentMediaTime()
        let seconds = min(0.1, now - (lastFrame ?? now))
        lastFrame = now
        // 刚打开时水从屏幕底下涨上来。
        let level = surface ?? height + 60
        surface = level + (target - level) * (1 - exp(-3.4 * seconds))
        sky = sky?.moved(toward: skyTarget, by: 1 - exp(-1.6 * seconds)) ?? skyTarget
        lightning.step(seconds, storm: skyTarget.storm)
        let tilt = Tilt.shared.now
        water.step(seconds, toward: tilt.angle, lean: tilt.lean, push: tilt.push)
    }

    /// 水面平静、也没人碰的时候，60 帧和 120 帧看不出区别，少画一半省电。
    private var isCalm: Bool {
        abs(water.spin) < 0.03 && abs(water.liftSpeed) < 4 && abs((surface ?? 0) - target) < 1 && CACurrentMediaTime() - lastTouched > 2
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let size = view.bounds.size
        // App 在后台时，系统不允许用显卡。
        guard size.width > 0, size.height > 0, UIApplication.shared.applicationState != .background else { return }
        advance(height: size.height)
        let speed = isCalm ? 60 : 120
        if view.preferredFramesPerSecond != speed { view.preferredFramesPerSecond = speed }

        guard let tools = Self.tools, let buffer = tools.queue.makeCommandBuffer() else { return }
        let sky = sky ?? skyTarget
        let table = Self.ocean.table(at: water.time, strength: sky.waves)
        tools.fill(tools.waves, using: tools.waveStep, in: buffer) {
            $0.setFragmentBytes(table, length: MemoryLayout<SIMD4<Float>>.stride * table.count, index: 0)
        }
        tools.fill(tools.light, using: tools.lightStep, in: buffer) {
            $0.setFragmentTexture(tools.waves, index: 0)
        }

        // 屏幕的画布最后才要，拿得越晚越流畅。
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let level = surface ?? target
        let lift = WaterSurface.shownLift(water.lift, level: Double(level))
        var input = SeaInput(size: SIMD2(Float(size.width), Float(size.height)),
                             sun: SIMD2(Float(sky.sunX), Float(sky.sunY)),
                             scale: Float(view.drawableSize.width / size.width),
                             time: Float(water.time),
                             surface: Float(level - scroll - CGFloat(lift + water.swell)),
                             tilt: Float(water.angle),
                             eye: Float(lift),
                             night: Float(sky.night),
                             dusk: Float(sky.dusk),
                             shine: Float(sky.shine),
                             cloud: Float(sky.cloud),
                             rain: Float(sky.rain),
                             snow: Float(sky.snow),
                             fog: Float(sky.fog),
                             flash: Float(lightning.flash),
                             bolt: Float(lightning.count))
        let ripples = water.ripples.map { Float($0) }
        encoder.setRenderPipelineState(tools.seaStep)
        encoder.setFragmentBytes(&input, length: MemoryLayout<SeaInput>.stride, index: 0)
        encoder.setFragmentBytes(ripples, length: MemoryLayout<Float>.stride * ripples.count, index: 1)
        encoder.setFragmentTexture(tools.waves, index: 0)
        encoder.setFragmentTexture(tools.light, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

final class SeaMetalView: MTKView {
    override func layoutSubviews() {
        super.layoutSubviews()
        // 水是柔和的，用两倍精度就够清楚，比三倍省一半多的电。
        drawableSize = CGSize(width: bounds.width * 2, height: bounds.height * 2)
        if isPaused { draw() }
    }
}

struct SeaView: UIViewRepresentable {
    let sea: Sea
    /// 水面离屏幕顶上多远。负数表示整个屏幕都在水下。
    let surface: CGFloat
    let sky: SeaSky
    let isMoving: Bool

    func makeUIView(context: Context) -> SeaMetalView {
        let view = SeaMetalView(frame: .zero, device: Sea.device)
        view.colorPixelFormat = .bgra8Unorm
        view.autoResizeDrawable = false
        view.isUserInteractionEnabled = false
        view.preferredFramesPerSecond = 120
        view.delegate = sea
        sea.view = view
        return view
    }

    func updateUIView(_ view: SeaMetalView, context: Context) {
        sea.update(surface: surface, sky: sky, isMoving: isMoving)
        view.isPaused = !isMoving
        if !isMoving { view.draw() }
    }

    static func dismantleUIView(_ view: SeaMetalView, coordinator: ()) {
        view.isPaused = true
        view.delegate = nil
        Tilt.shared.stop()
    }
}
