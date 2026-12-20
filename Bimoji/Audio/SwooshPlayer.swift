import AVFoundation

/// はらいでペンを抜いた瞬間の「さっ」という音。
/// 音声ファイルは使わず、起動時にノイズから合成してメモリに置いておく。
/// AVAudioEngine を起動したままにしておき、ペンを離したらすぐ scheduleBuffer するので遅延が小さい。
final class SwooshPlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private var buffers: [AVAudioPCMBuffer] = []

    init() {
        format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        buffers = (0..<4).compactMap { makeSwoosh(seed: UInt32(17 + $0 * 101), variation: Float($0) / 3) }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: [.mixWithOthers])
        try? session.setPreferredIOBufferDuration(0.005)
        try? session.setActive(true)

        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.start()
        }
        start()
    }

    private func start() {
        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
        }
        if engine.isRunning && !player.isPlaying { player.play() }
    }

    /// intensity: 0...1（ペンを抜いたスピードで音量を変える）
    func play(intensity: Float) {
        start()
        guard engine.isRunning, let buffer = buffers.randomElement() else { return }
        player.volume = 0.45 + 0.55 * intensity
        player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    /// 「さっ」：立ち上がりの速いホワイトノイズを、高い音から少し下がっていくバンドパスに通す
    private func makeSwoosh(seed: UInt32, variation: Float) -> AVAudioPCMBuffer? {
        let sampleRate = Float(format.sampleRate)
        let duration: Float = 0.2 + 0.04 * variation
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frameCount

        var rng = seed
        func noise() -> Float {
            rng = rng &* 1_664_525 &+ 1_013_904_223
            return Float(rng >> 8) / Float(1 << 24) * 2 - 1
        }

        // RBJ バンドパス（中心周波数を毎サンプル更新）
        var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0
        let attack: Float = 0.006
        let fStart: Float = 6_500 - 800 * variation
        let fEnd: Float = 2_600
        let q: Float = 1.1
        var peak: Float = 0
        let n = Int(frameCount)

        for i in 0..<n {
            let t = Float(i) / sampleRate
            let progress = t / duration
            let f0 = fStart * powf(fEnd / fStart, progress)
            let w0 = 2 * Float.pi * f0 / sampleRate
            let alpha = sinf(w0) / (2 * q)
            let a0 = 1 + alpha
            let b0 = alpha / a0, b2 = -alpha / a0
            let a1 = -2 * cosf(w0) / a0, a2 = (1 - alpha) / a0

            let x = noise()
            let y = b0 * x + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y

            // 「さ」の立ち上がり → 「っ」で素早く消える
            var env: Float = t < attack ? t / attack : expf(-(t - attack) / 0.055)
            let fadeOut: Float = 0.012
            if t > duration - fadeOut { env *= max(0, (duration - t) / fadeOut) }
            // ほんの少し「すれる」ゆらぎを加える
            env *= 1 + 0.15 * sinf(2 * Float.pi * 38 * t)

            let v = y * env
            data[i] = v
            peak = max(peak, abs(v))
        }
        if peak > 0 {
            let gain = 0.8 / peak
            for i in 0..<n { data[i] *= gain }
        }
        return buffer
    }
}
