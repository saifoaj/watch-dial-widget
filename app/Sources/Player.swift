import AVFoundation
import QuartzCore

/// Plays a piece of sound in step with the screen, and lets go of the speakers afterwards.
final class Player {
    private let queue = DispatchQueue(label: "sound", qos: .userInitiated)
    private var engine: AVAudioEngine?, node: AVAudioPlayerNode?, turn = 0
    private(set) var report = ""

    /// `start` is the first frame it belongs to, on the clock of `CACurrentMediaTime`.
    func play(start: CFTimeInterval, _ make: @escaping () -> Soundtrack) {
        turn += 1; let mine = turn
        queue.async { [self] in
            let track = make(), e = AVAudioEngine(), p = AVAudioPlayerNode(), f = AVAudioFormat(standardFormatWithSampleRate: Soundtrack.rate, channels: 2)!
            e.attach(p); e.connect(p, to: e.mainMixerNode, format: f)
            if args.contains("--mute") { e.mainMixerNode.outputVolume = 0 }
            do { try e.start() } catch { report = "no sound: \(error.localizedDescription)"; return }
            let late = e.outputNode.presentationLatency, begin = max(0, CACurrentMediaTime() + 0.05 - (start - late)), from = min(track.left.count - 1, Int(begin * Soundtrack.rate)), n = track.left.count - from
            guard let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(n)) else { return }
            b.frameLength = AVAudioFrameCount(n); track.left.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress! + from, count: n) }; track.right.withUnsafeBufferPointer { b.floatChannelData![1].update(from: $0.baseAddress! + from, count: n) }
            p.scheduleBuffer(b); p.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: start - late + Double(from) / Soundtrack.rate)))
            engine = e; node = p; report = String(format: "sound: ready %.0f ms into the film, output delay %.0f ms allowed for", (begin - 0.05 + late) * 1000, late * 1000)
            queue.asyncAfter(deadline: .now() + Double(n) / Soundtrack.rate + 0.4) { if self.turn == mine { self.close() } }
        }
    }
    /// Fades out quickly.
    func stop() {
        turn += 1
        queue.async { [self] in
            guard let node else { return }
            for i in 1...12 { queue.asyncAfter(deadline: .now() + Double(i) * 0.02) { node.volume = 1 - Float(i) / 12 } }
            queue.asyncAfter(deadline: .now() + 0.3) { if self.node === node { self.close() } }
        }
    }
    private func close() { node?.stop(); engine?.stop(); node = nil; engine = nil }

    // MARK: sounds that cannot be known beforehand

    private var hand: (engine: AVAudioEngine, voices: [AVAudioPlayerNode], clips: [Soundtrack.Clip: AVAudioPCMBuffer])?, next = 0, taps = 0
    /// Plays a small sound at once. The speakers are kept for a few seconds in case more follow.
    func tap(_ c: Soundtrack.Clip, level: Float = 1, pan: Float = 0) {
        queue.async { [self] in
            if hand == nil {
                let e = AVAudioEngine(), f = AVAudioFormat(standardFormatWithSampleRate: Soundtrack.rate, channels: 2)!; var clips = [Soundtrack.Clip: AVAudioPCMBuffer]()
                for c in Soundtrack.Clip.allCases {
                    let t = Soundtrack(clip: c), b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(t.left.count))!; b.frameLength = b.frameCapacity
                    t.left.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }; t.right.withUnsafeBufferPointer { b.floatChannelData![1].update(from: $0.baseAddress!, count: $0.count) }; clips[c] = b
                }
                let voices = (0..<8).map { _ in AVAudioPlayerNode() }; for v in voices { e.attach(v); e.connect(v, to: e.mainMixerNode, format: f) }
                if args.contains("--mute") { e.mainMixerNode.outputVolume = 0 }
                do { try e.start() } catch { return }; voices.forEach { $0.play() }; hand = (e, voices, clips)
            }
            guard let h = hand else { return }; let v = h.voices[next % h.voices.count]; next += 1; taps += 1; let mine = taps
            v.volume = level; v.pan = max(-1, min(1, pan)); v.scheduleBuffer(h.clips[c]!, at: nil, options: .interrupts)
            queue.asyncAfter(deadline: .now() + 4) { if self.taps == mine { self.hand?.engine.stop(); self.hand = nil } }
        }
    }
}
