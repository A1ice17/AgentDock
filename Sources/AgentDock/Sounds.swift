import AppKit
import Foundation

/// AgentDock 自己的提示音：在 app 里现场合成，不用任何现成的音效文件。
/// 音色像一颗小玻璃铃：几毫秒的起音 + 少量不协和泛音 + 很快的衰减，开头再加一下极短的高频「嗒」，听起来清脆、不拖泥带水。
///   请你批准 → 三声「嗒嗒-叮」：两下短促的同音轻敲（B6）再落到更高的 E7，最醒目，等你点批准 / 拒绝
///   需要你   → 上行两声「叮-叮」（E6 → B6），稍醒目（提问、通知等）
///   完成     → 一声更轻、更高的「叮」（G6 → 尾音带一点 D7 泛光）
enum AlertSound: String, CaseIterable {
    case crisp, system, off

    var label: String {
        switch self {
        case .crisp: L("清脆")
        case .system: L("系统")
        case .off: L("关闭")
        }
    }
}

enum Sounds {
    static let prefKey = "alertSound"

    static var choice: AlertSound {
        AlertSound(rawValue: UserDefaults.standard.string(forKey: prefKey) ?? "") ?? .crisp
    }

    enum Kind { case approval, waiting, done }

    private static var lastPlayed = Date.distantPast
    private static var cache: [String: NSSound] = [:]

    /// 播放提示音；连续多个事件挤在一起时只响一次
    static func play(_ kind: Kind, force: Bool = false) {
        let choice = self.choice
        guard choice != .off else { return }
        guard force || Date().timeIntervalSince(lastPlayed) > 1.2 else { return }
        lastPlayed = Date()
        switch choice {
        case .crisp:
            let key = "\(kind)"
            let samples: () -> [Double] = { switch kind { case .approval: approvalSamples(); case .waiting: waitingSamples(); case .done: doneSamples() } }
            let sound = cache[key] ?? NSSound(data: wav(samples()))
            cache[key] = sound
            sound?.stop()
            sound?.play()
        case .system:
            NSSound(named: kind == .done ? "Tink" : (kind == .approval ? "Ping" : "Glass"))?.play()
        case .off:
            break
        }
    }

    // MARK: - 合成

    private static let rate = 44_100.0

    /// 一颗「玻璃铃」：基音 + 两个偏高的不协和泛音（像玻璃 / 金属的 2.76、5.40 倍），各自衰减得更快
    private static func bell(_ freq: Double, at start: Double, gain: Double, decay: Double, into buf: inout [Double]) {
        let partials: [(ratio: Double, amp: Double, decay: Double)] = [
            (1.0, 1.0, decay),
            (2.76, 0.32, decay * 0.45),
            (5.40, 0.12, decay * 0.22),
        ]
        let startIndex = Int(start * rate)
        let length = Int((decay * 5) * rate)
        for i in 0..<length where startIndex + i < buf.count {
            let t = Double(i) / rate
            let attack = min(1, t / 0.0025)           // 2.5 ms 起音，足够脆又不会「啪」
            var v = 0.0
            for p in partials {
                v += p.amp * sin(2 * .pi * freq * p.ratio * t) * exp(-t / p.decay)
            }
            buf[startIndex + i] += gain * attack * v
        }
        // 开头 4 ms 的高频「嗒」：高通过的噪声，给出清脆的边缘
        var last = 0.0, prev = 0.0
        var seed: UInt32 = 0x9E3779B9 &+ UInt32(freq)
        for i in 0..<Int(0.004 * rate) where startIndex + i < buf.count {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let noise = Double(seed >> 8) / Double(1 << 24) * 2 - 1
            let hp = noise - prev + 0.92 * last        // 一阶高通
            prev = noise; last = hp
            let env = exp(-Double(i) / rate / 0.0012)
            buf[startIndex + i] += gain * 0.18 * hp * env
        }
    }

    /// 请你批准：两下短促轻敲 + 一声更高的「叮」，节奏像敲门，一听就知道要你动手
    static func approvalSamples() -> [Double] {
        var buf = [Double](repeating: 0, count: Int(1.0 * rate))
        bell(1975.5, at: 0.0, gain: 0.22, decay: 0.05, into: &buf)    // B6 短
        bell(1975.5, at: 0.085, gain: 0.22, decay: 0.05, into: &buf)  // B6 短
        bell(2637.0, at: 0.19, gain: 0.30, decay: 0.26, into: &buf)   // E7 长
        return buf
    }

    static func waitingSamples() -> [Double] {
        var buf = [Double](repeating: 0, count: Int(0.9 * rate))
        bell(1318.5, at: 0.0, gain: 0.32, decay: 0.16, into: &buf)    // E6
        bell(1975.5, at: 0.11, gain: 0.30, decay: 0.24, into: &buf)   // B6
        return buf
    }

    static func doneSamples() -> [Double] {
        var buf = [Double](repeating: 0, count: Int(0.9 * rate))
        bell(1568.0, at: 0.0, gain: 0.24, decay: 0.22, into: &buf)    // G6
        bell(2349.3, at: 0.0, gain: 0.07, decay: 0.12, into: &buf)    // D7，一点亮光
        return buf
    }

    /// 16 位单声道 WAV；末尾 20 ms 淡出，峰值限制在 0.9 以内
    static func wav(_ samples: [Double]) -> Data {
        let peak = max(samples.map(abs).max() ?? 1, 1e-6)
        let scale = peak > 0.9 ? 0.9 / peak : 1
        let fade = Int(0.02 * rate)
        var pcm = Data(capacity: samples.count * 2)
        for (i, s) in samples.enumerated() {
            let tail = i > samples.count - fade ? Double(samples.count - i) / Double(fade) : 1
            let v = Int16(max(-1, min(1, s * scale * tail)) * Double(Int16.max))
            withUnsafeBytes(of: v.littleEndian) { pcm.append(contentsOf: $0) }
        }
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + pcm.count)); d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate) * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(pcm.count)); d.append(pcm)
        return d
    }
}
