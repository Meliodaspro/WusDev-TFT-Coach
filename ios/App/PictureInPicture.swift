import AVFoundation
import CoreMedia
import Foundation
import AVKit
import CoreVideo
import SwiftUI
import UIKit

final class PictureInPicture: NSObject, ObservableObject {
    let displayLayer = AVSampleBufferDisplayLayer()
    @Published private(set) var isSupported = AVPictureInPictureController.isPictureInPictureSupported()
    @Published private(set) var isStarting = false
    @Published private(set) var isActive = false
    @Published private(set) var status = "Đang chuẩn bị PiP…"

    var adviceTitle = "Chờ kết nối backend"
    var adviceDetail = ""

    private var controller: AVPictureInPictureController?
    private var observation: NSKeyValueObservation?
    private var timer: Timer?
    private var readinessTimeout: DispatchWorkItem?
    private let startedAt = ProcessInfo.processInfo.systemUptime

    func prepare() {
        guard timer == nil else { return }
        displayLayer.videoGravity = .resizeAspect
        renderFrame()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.renderFrame() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        guard isSupported else {
            status = "Thiết bị này không hỗ trợ PiP."
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        } catch {
            status = "Không cấu hình được phiên phát: \(error.localizedDescription)"
        }
        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: displayLayer, playbackDelegate: self
        )
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.requiresLinearPlayback = true
        self.controller = controller
        observation = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) {
            [weak self] controller, _ in
            let possible = controller.isPictureInPicturePossible
            DispatchQueue.main.async {
                if possible { self?.startIfReady() }
            }
        }
        status = "Mở PiP để xem tư vấn khi đang chơi TFT."
    }

    func toggle() {
        guard let controller else { return }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else if !isStarting {
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
                try session.setActive(true)
                isStarting = true
                status = "Đang chờ iOS mở PiP…"
                let timeout = DispatchWorkItem { [weak self] in
                    guard let self, self.isStarting else { return }
                    self.isStarting = false
                    self.status = self.displayLayer.sampleBufferRenderer.status == .rendering
                        ? "iOS chưa cho phép PiP. Thử mở PiP trước khi bắt đầu livestream."
                        : "PiP chưa có khung hình hiển thị. Hãy mở lại app và thử lại."
                    self.deactivateAudio()
                }
                readinessTimeout = timeout
                DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: timeout)
                controller.invalidatePlaybackState()
                startIfReady()
            } catch {
                status = "Không thiết lập được phiên phát cho PiP: \(error.localizedDescription)"
            }
        }
    }

    private func startIfReady() {
        guard isStarting, readinessTimeout != nil, let controller,
              controller.isPictureInPicturePossible else { return }
        readinessTimeout?.cancel()
        readinessTimeout = nil
        controller.startPictureInPicture()
    }

    private func deactivateAudio() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    deinit { timer?.invalidate() }

    private func renderFrame() {
        let renderer = displayLayer.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        guard renderer.isReadyForMoreMediaData else { return }

        let width = 640
        let height = 360
        let attributes: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]]
        var pixelBuffer: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                  attributes as CFDictionary, &pixelBuffer) == kCVReturnSuccess,
              let pixelBuffer else { return }
        let elapsed = Int(ProcessInfo.processInfo.systemUptime - startedAt)
        let clock = String(format: "%02d:%02d", elapsed / 60, elapsed % 60)
        guard drawFrame(into: pixelBuffer, width: width, height: height, clock: clock) else { return }

        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
                    imageBuffer: pixelBuffer, formatDescriptionOut: &format) == noErr,
              let format else { return }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 1),
                                       presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                       decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault,
                    imageBuffer: pixelBuffer, formatDescription: format, sampleTiming: &timing,
                    sampleBufferOut: &sample) == noErr, let sample else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           let attachment = CFArrayGetValueAtIndex(attachments, 0) {
            let dictionary = unsafeBitCast(attachment, to: CFMutableDictionary.self)
            CFDictionarySetValue(dictionary,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        renderer.enqueue(sample)
    }

    private func drawFrame(into buffer: CVPixelBuffer, width: Int, height: Int, clock: String) -> Bool {
        guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width,
                                      height: height, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo) else { return false }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        context.setFillColor(UIColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        ("WusDev TFT Coach" as NSString).draw(at: CGPoint(x: 32, y: 35),
            withAttributes: [.font: UIFont.boldSystemFont(ofSize: 42), .foregroundColor: UIColor.white])
        (adviceTitle as NSString).draw(with: CGRect(x: 32, y: 110, width: 576, height: 126),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: [.font: UIFont.boldSystemFont(ofSize: 34), .foregroundColor: UIColor.systemMint],
            context: nil)
        (adviceDetail as NSString).draw(with: CGRect(x: 32, y: 242, width: 576, height: 65),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: [.font: UIFont.systemFont(ofSize: 26), .foregroundColor: UIColor.white],
            context: nil)
        (clock as NSString).draw(at: CGPoint(x: 32, y: 318),
            withAttributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: 22, weight: .medium),
                             .foregroundColor: UIColor.lightGray])
        return true
    }
}

extension PictureInPicture: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        isStarting = false
        isActive = true
        status = "PiP đang chạy"
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        isActive = false
        status = "Đã dừng PiP"
        deactivateAudio()
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        isStarting = false
        let detail = error as NSError
        status = "Không mở được PiP (\(detail.domain) \(detail.code)): \(detail.localizedDescription)"
        deactivateAudio()
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler
                                    completionHandler: @escaping (Bool) -> Void) {
        completionHandler(displayLayer.superlayer != nil)
    }
}

extension PictureInPicture: AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {}
    func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { false }

    func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

struct PiPPreview: UIViewRepresentable {
    let displayLayer: AVSampleBufferDisplayLayer

    final class PreviewView: UIView {
        let displayLayer: AVSampleBufferDisplayLayer

        init(displayLayer: AVSampleBufferDisplayLayer) {
            self.displayLayer = displayLayer
            super.init(frame: .zero)
            layer.addSublayer(displayLayer)
            backgroundColor = .black
        }

        required init?(coder: NSCoder) { return nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            displayLayer.frame = bounds
        }
    }

    func makeUIView(context: Context) -> PreviewView { PreviewView(displayLayer: displayLayer) }
    func updateUIView(_ view: PreviewView, context: Context) {}
}
