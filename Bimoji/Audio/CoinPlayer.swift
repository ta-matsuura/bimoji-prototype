import AVFoundation

/// ごほうびを買ったときの「チャリーン」。SwooshPlayer と同じく、音声ファイルを使わずに合成する。
/// 高めの 2 音（シ → ミ）を少しずらして鳴らし、キラッと残るように倍音と余韻をつける。
final class CoinPlayer {
    static let shared = CoinPlayer()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var buffer: AVAudioPCMBuffer?

    private init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        buffer = makeCoin()

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: [.mixWithOthers])
        try? session.setActive(true)
    }

    func play() {
        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
        }
        guard engine.isRunning, let buffer else { return }
        if !player.isPlaying { player.play() }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts)
    }

    private func makeCoin() -> AVAudioPCMBuffer? {
        let sr = Float(format.sampleRate)
        let duration: Float = 0.9
        let frames = AVAudioFrameCount(sr * duration)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let out = buf.floatChannelData?[0] else { return nil }
        buf.frameLength = frames

        // (開始秒, 周波数, 音量, 減衰の速さ)
        let notes: [(Float, Float, Float, Float)] = [
            (0.00, 987.77, 0.45, 18),   // シ（短く）
            (0.07, 1318.51, 0.50, 4.5), // ミ（長く響く）
        ]
        for i in 0..<Int(frames) {
            let t = Float(i) / sr
            var v: Float = 0
            for (start, f, amp, decay) in notes where t >= start {
                let u = t - start
                let attack = min(1, u / 0.003)
                let env = attack * exp(-decay * u)
                // 基音 + 少しの倍音で金属っぽく
                v += amp * env * (sin(2 * .pi * f * u) + 0.25 * sin(2 * .pi * f * 2.76 * u) + 0.12 * sin(2 * .pi * f * 5.4 * u))
            }
            out[i] = max(-1, min(1, v * 0.6))
        }
        return buf
    }
}
