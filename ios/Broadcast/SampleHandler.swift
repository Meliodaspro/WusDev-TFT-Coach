import Foundation
import CoreMedia
import CoreVideo
import CoreImage
import CryptoKit
import ImageIO
import ReplayKit
import UniformTypeIdentifiers

final class SampleHandler: RPBroadcastSampleHandler {
    private let imageContext = CIContext(options: [.cacheIntermediates: false])
    private var uploader: FrameUploader?
    private var nextFrameAt: TimeInterval = 0
    private var paused = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        guard let configuration = BroadcastConfiguration.load() else {
            finishBroadcastWithError(NSError(domain: "cloud.wusdev.tftcoach.broadcast", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Hãy lưu cấu hình backend trong WusDev TFT Coach."]))
            return
        }
        nextFrameAt = 0
        paused = false
        uploader = FrameUploader(configuration: configuration)
    }

    override func broadcastPaused() { paused = true }
    override func broadcastResumed() { paused = false }

    override func broadcastFinished() {
        uploader?.cancel()
        uploader = nil
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video, !paused, let uploader else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= nextFrameAt, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              uploader.slot.wait(timeout: .now()) == .success else { return }
        nextFrameAt = now + Double(uploader.configuration.interval)
        guard let jpeg = makeJPEG(buffer, sample: sampleBuffer) else {
            uploader.slot.signal()
            return
        }
        Task { await uploader.send(jpeg) }
    }

    private func makeJPEG(_ buffer: CVPixelBuffer, sample: CMSampleBuffer) -> Data? {
        var image = CIImage(cvPixelBuffer: buffer)
        if let number = CMGetAttachment(sample, key: RPVideoSampleOrientationKey as CFString,
                                        attachmentModeOut: nil) as? NSNumber,
           let orientation = CGImagePropertyOrientation(rawValue: number.uint32Value) {
            image = image.oriented(orientation)
        }
        let scale = min(1, 960 / max(image.extent.width, image.extent.height))
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cgImage = imageContext.createCGImage(image, from: image.extent.integral) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString,
                                                                   1, nil) else { return nil }
        CGImageDestinationAddImage(destination, cgImage,
                                  [kCGImageDestinationLossyCompressionQuality: 0.65] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

private final class FrameUploader: NSObject, URLSessionTaskDelegate {
    struct SessionResponse: Decodable { let session_id: String }

    let configuration: BroadcastConfiguration
    let slot = DispatchSemaphore(value: 1)
    private var network: URLSession!
    // The semaphore allows only one frame task to access this state at a time.
    private var sessionID: String?
    private var lastDigest: SHA256.Digest?
    private var lastUploadAt: TimeInterval = 0

    init(configuration: BroadcastConfiguration) {
        self.configuration = configuration
        super.init()
        let options = URLSessionConfiguration.ephemeral
        options.timeoutIntervalForRequest = 8
        options.timeoutIntervalForResource = 12
        network = URLSession(configuration: options, delegate: self, delegateQueue: nil)
    }

    func cancel() { network.invalidateAndCancel() }

    func send(_ jpeg: Data) async {
        defer { slot.signal() }
        let digest = SHA256.hash(data: jpeg)
        let now = ProcessInfo.processInfo.systemUptime
        guard digest != lastDigest || now - lastUploadAt >= 30 else { return }

        do {
            if sessionID == nil {
                let (data, response) = try await network.data(for: request("session"))
                guard (response as? HTTPURLResponse)?.statusCode == 201 else { return }
                sessionID = try JSONDecoder().decode(SessionResponse.self, from: data).session_id
            }
            guard let sessionID else { return }
            var frame = request("frame")
            frame.setValue(sessionID, forHTTPHeaderField: "X-Session-ID")
            frame.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
            let (_, response) = try await network.upload(for: frame, from: jpeg)
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200:
                lastDigest = digest
                lastUploadAt = now
            case 404:
                self.sessionID = nil
                lastDigest = nil
            default:
                break
            }
        } catch {
            // ReplayKit continues with the next eligible frame after a transport failure.
        }
    }

    private func request(_ endpoint: String) -> URLRequest {
        let url = configuration.baseURL.appendingPathComponent("api").appendingPathComponent(endpoint)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        return request
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
