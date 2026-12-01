import AVFoundation
import Foundation
import React
import UIKit

@objc(AgyPcmAudioEngine)
final class AgyPcmAudioEngine: NSObject {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var configured = false

    @objc
    static func requiresMainQueueSetup() -> Bool { false }

    @objc(playPcm:sampleRate:resolver:rejecter:)
    func playPcm(
        _ samples: [NSNumber],
        sampleRate: NSNumber,
        resolver: @escaping RCTPromiseResolveBlock,
        rejecter: @escaping RCTPromiseRejectBlock
    ) {
        let rate = sampleRate.doubleValue
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else {
            resolver(nil)
            return
        }

        buffer.frameLength = AVAudioFrameCount(samples.count)
        if let channel = buffer.floatChannelData?[0] {
            for (i, v) in samples.enumerated() {
                channel[i] = v.floatValue
            }
        }

        if !configured {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            try? engine.start()
            configured = true
        }

        player.scheduleBuffer(buffer, at: nil, options: []) {
            resolver(nil)
        }
        if !player.isPlaying {
            player.play()
        }
    }
}

@objc(AgyHaptics)
final class AgyHaptics: NSObject {
    @objc
    static func requiresMainQueueSetup() -> Bool { true }

    @objc(trigger:)
    func trigger(_ kind: String) {
        DispatchQueue.main.async {
            let generator = UINotificationFeedbackGenerator()
            switch kind {
            case "approval":
                generator.notificationOccurred(.warning)
            case "success":
                generator.notificationOccurred(.success)
            default:
                generator.notificationOccurred(.error)
            }
        }
    }
}
