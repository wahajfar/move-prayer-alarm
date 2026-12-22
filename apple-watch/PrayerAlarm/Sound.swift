import Foundation

/// The alarm's sound, on top of the taps on the wrist. The raw values are saved in the settings.
enum Sound: Int, CaseIterable {
    case athan, chirp, tapsOnly

    var title: String { ["Athan tune", "Chirp", "Taps only"][rawValue] }

    /// [pitch in Hz, length in ms]. The athan tune is the rise-and-hold shape of the opening "Allahu Akbar", as in the Garmin app.
    var notes: [(Double, Double)]? {
        switch self {
        case .athan: return [(587, 300), (880, 1000), (880, 250), (932, 250), (880, 800)]
        case .chirp: return [(1900, 200), (2200, 200), (1900, 200), (2200, 300)]
        case .tapsOnly: return nil
        }
    }

    /// The notes as a 16-bit mono WAV file, each faded in and out so it doesn't click.
    static func wav(_ notes: [(Double, Double)]) -> Data {
        let rate = 22050.0
        var pcm = Data()
        for (hz, ms) in notes {
            let n = Int(rate * ms / 1000)
            for i in 0..<n {
                let t = Double(i) / rate
                let fade = min(1, Double(min(i, n - i)) / (rate * 0.02))
                let v = (sin(2 * .pi * hz * t) + 0.3 * sin(4 * .pi * hz * t)) / 1.3 * fade * 0.9
                withUnsafeBytes(of: Int16(v * 32767).littleEndian) { pcm.append(contentsOf: $0) }
            }
        }
        func int<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        return Data("RIFF".utf8) + int(UInt32(36 + pcm.count)) + Data("WAVEfmt ".utf8) + int(UInt32(16)) + int(UInt16(1)) + int(UInt16(1))
            + int(UInt32(rate)) + int(UInt32(rate * 2)) + int(UInt16(2)) + int(UInt16(16)) + Data("data".utf8) + int(UInt32(pcm.count)) + pcm
    }
}
