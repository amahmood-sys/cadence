import AVFoundation
import UIKit

/// Front-camera timelapse for a recorded focus session: one frame every `frameInterval`
/// seconds, written at `playbackFPS`, so a 25-minute block plays back in about 25 seconds.
/// One clip per work block. Clips never leave the device unless the person saves or shares one.
// @unchecked: every mutable property is touched only on `queue` (see below).
final class FocusRecorder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    static let frameInterval: Double = 2
    static let playbackFPS: Int32 = 30
    /// Clips nobody saved or deleted are swept after this long.
    static let clipLifetime: TimeInterval = 24 * 60 * 60

    let session = AVCaptureSession()
    /// Interruptions and runtime errors, delivered on the main queue.
    var onInterrupted: (() -> Void)?

    // Everything below is touched only on `queue`, which is also the frame delegate's queue.
    private let queue = DispatchQueue(label: "com.aayanmahmood.cadence.focus-recorder")
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var fileURL: URL?
    private var frameCount: Int64 = 0
    private var lastFrameTime: CMTime = .invalid
    private var blockStartedAt = Date()
    private var observers: [NSObjectProtocol] = []
    private var videoConnection: AVCaptureConnection?
    /// Tracks which way up the phone is held, so clips come out upright.
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?

    enum RecorderError: Error { case noCamera, unsupported }

    private static var frontCamera: AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }

    static var hasFrontCamera: Bool { frontCamera != nil }

    static var clipsDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FocusClips", isDirectory: true)
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func configure() throws {
        guard session.inputs.isEmpty else { return }
        guard let camera = Self.frontCamera else { throw RecorderError.noCamera }
        let cameraInput = try AVCaptureDeviceInput(device: camera)
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = session.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .medium
        guard session.canAddInput(cameraInput), session.canAddOutput(output) else { throw RecorderError.unsupported }
        session.addInput(cameraInput)
        session.addOutput(output)
        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        videoConnection = output.connection(with: .video)
        rotationCoordinator = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)

        observers = [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: session, queue: .main) { [weak self] _ in
                self?.onInterrupted?()
            }
        }
    }

    /// Starts the camera and a fresh clip file.
    func startBlock() {
        queue.async { [self] in
            resetWriter()
            blockStartedAt = Date()
            try? FileManager.default.createDirectory(at: Self.clipsDirectory, withIntermediateDirectories: true)
            fileURL = Self.clipsDirectory.appendingPathComponent("focus-\(UUID().uuidString).mp4")
            // Set per block, before the first frame, because the writer takes its dimensions
            // from that frame. A fixed 90° set during configuration came out sideways on device.
            let angle = rotationCoordinator?.videoRotationAngleForHorizonLevelCapture ?? 90
            if let videoConnection, videoConnection.isVideoRotationAngleSupported(angle) {
                videoConnection.videoRotationAngle = angle
            }
            if !session.isRunning { session.startRunning() }
        }
    }

    /// Stops the camera and closes the clip. Nil if nothing usable was written.
    func finishBlock() async -> URL? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                session.stopRunning()
                guard let writer, let input, let url = fileURL, frameCount > 0, writer.status == .writing else {
                    discardOnQueue()
                    continuation.resume(returning: nil)
                    return
                }
                input.markAsFinished()
                // Without an explicit end the last frame lasts 0s and a one-frame clip is empty.
                writer.endSession(atSourceTime: CMTime(value: frameCount, timescale: Self.playbackFPS))
                self.writer = nil
                self.input = nil
                adaptor = nil
                fileURL = nil
                writer.finishWriting {
                    continuation.resume(returning: writer.status == .completed ? url : nil)
                }
            }
        }
    }

    /// Stops the camera and deletes the clip in progress.
    func discardBlock() {
        queue.async { [self] in
            session.stopRunning()
            discardOnQueue()
        }
    }

    static func delete(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    static func sweepOldClips() {
        let cutoff = Date().addingTimeInterval(-clipLifetime)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: clipsDirectory, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for file in files {
            let created = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if created < cutoff { delete(file) }
        }
    }

    // MARK: - Frames

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let url = fileURL, let source = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if lastFrameTime.isValid, (time - lastFrameTime).seconds < Self.frameInterval { return }

        if writer == nil {
            makeWriter(url: url, width: CVPixelBufferGetWidth(source), height: CVPixelBufferGetHeight(source))
        }
        guard let input, input.isReadyForMoreMediaData, let adaptor, let pool = adaptor.pixelBufferPool else { return }

        // Drawn on a copy: the camera recycles its own buffers while the writer still holds them.
        var frame: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &frame)
        guard let frame else { return }
        Self.copyPixels(from: source, to: frame)
        Self.drawOverlay(on: frame, elapsed: Date().timeIntervalSince(blockStartedAt))

        if adaptor.append(frame, withPresentationTime: CMTime(value: frameCount, timescale: Self.playbackFPS)) {
            frameCount += 1
            lastFrameTime = time
        }
    }

    private func makeWriter(url: URL, width: Int, height: Int) {
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ])
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        guard writer.canAdd(input) else { return }
        writer.add(input)
        guard writer.startWriting() else { return }
        writer.startSession(atSourceTime: .zero)
        self.writer = writer
        self.input = input
        self.adaptor = adaptor
    }

    private func resetWriter() {
        writer = nil
        input = nil
        adaptor = nil
        fileURL = nil
        frameCount = 0
        lastFrameTime = .invalid
    }

    private func discardOnQueue() {
        if writer?.status == .writing { writer?.cancelWriting() }
        if let fileURL { Self.delete(fileURL) }
        resetWriter()
    }

    private static func copyPixels(from source: CVPixelBuffer, to destination: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(source, .readOnly)
        CVPixelBufferLockBaseAddress(destination, [])
        defer {
            CVPixelBufferUnlockBaseAddress(destination, [])
            CVPixelBufferUnlockBaseAddress(source, .readOnly)
        }
        guard let from = CVPixelBufferGetBaseAddress(source), let to = CVPixelBufferGetBaseAddress(destination) else { return }
        let fromRow = CVPixelBufferGetBytesPerRow(source)
        let toRow = CVPixelBufferGetBytesPerRow(destination)
        let rows = min(CVPixelBufferGetHeight(source), CVPixelBufferGetHeight(destination))
        for row in 0..<rows {
            memcpy(to + row * toRow, from + row * fromRow, min(fromRow, toRow))
        }
    }

    /// "Cadence 12:34" in a pill, bottom-left. Drawn after mirroring, so it reads correctly.
    private static func drawOverlay(on buffer: CVPixelBuffer, elapsed: TimeInterval) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return }
        // UIKit text drawing expects a top-left origin.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }

        let seconds = Int(elapsed)
        let clock = seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
        // Sized against a 720-wide frame so it scales with whatever the camera delivers.
        let scale = CGFloat(min(width, height)) / 720
        let text = NSAttributedString(string: "Cadence  \(clock)", attributes: [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 26 * scale, weight: .semibold),
            .foregroundColor: UIColor.white,
        ])
        let size = text.size()
        let padding = 12 * scale
        let margin = 28 * scale
        let box = CGRect(
            x: margin, y: CGFloat(height) - margin - size.height - padding * 2,
            width: size.width + padding * 2.4, height: size.height + padding * 2
        )
        UIColor.black.withAlphaComponent(0.45).setFill()
        UIBezierPath(roundedRect: box, cornerRadius: box.height / 2).fill()
        text.draw(at: CGPoint(x: box.minX + padding * 1.2, y: box.minY + padding))
    }
}
