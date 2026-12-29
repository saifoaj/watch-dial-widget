import AVFoundation
import QuartzCore

/// Plays the show's sound in step with the screen, and lets go of the speakers afterwards.
final class Player {
    private let queue = DispatchQueue(label: "sound", qos: .userInitiated)
    private var engine: AVAudioEngine?, node: AVAudioPlayerNode?, turn = 0
    private(set) var report = ""

    /// `start` is the film's first frame, on the clock of `CACurrentMediaTime`.
    func play(_ show: Show, start: CFTimeInterval, beat: Double, pan: Double) {
        turn += 1; let mine = turn
        queue.async { [self] in
            let track = Soundtrack(show: show, beat: beat, pan: pan), e = AVAudioEngine(), p = AVAudioPlayerNode(), f = AVAudioFormat(standardFormatWithSampleRate: Soundtrack.rate, channels: 2)!
            e.attach(p); e.connect(p, to: e.mainMixerNode, format: f)
            if args.contains("--mute") { e.mainMixerNode.outputVolume = 0 }
            do { try e.start() } catch { report = "no sound: \(error.localizedDescription)"; return }
            let late = e.outputNode.presentationLatency, begin = max(0, CACurrentMediaTime() + 0.05 - (start - late)), from = min(track.left.count - 1, Int(begin * Soundtrack.rate)), n = track.left.count - from
            guard let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(n)) else { return }
            b.frameLength = AVAudioFrameCount(n); track.left.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress! + from, count: n) }; track.right.withUnsafeBufferPointer { b.floatChannelData![1].update(from: $0.baseAddress! + from, count: n) }
            p.scheduleBuffer(b); p.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: start - late + Double(from) / Soundtrack.rate)))
            engine = e; node = p; report = String(format: "sound: ready %.0f ms into the film, output delay %.0f ms allowed for", (begin - 0.05 + late) * 1000, late * 1000)
            queue.asyncAfter(deadline: .now() + Show.length + 1.6) { if self.turn == mine { self.close() } }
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
}
