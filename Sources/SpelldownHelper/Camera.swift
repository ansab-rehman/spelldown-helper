import AVFoundation
import CoreImage

/// Capture session. Delivers each frame as an unmirrored CGImage on a background queue.
final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    var onFrame: (@Sendable (CGImage) -> Void)?

    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "spelldown.camera.session")
    private let frameQueue = DispatchQueue(label: "spelldown.camera.frames", qos: .userInitiated)
    private let context = CIContext()

    static func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video, position: .unspecified
        ).devices
    }

    func use(deviceID: String, completion: @escaping @Sendable (String?) -> Void) {
        sessionQueue.async { [self] in
            guard let device = AVCaptureDevice(uniqueID: deviceID),
                  let input = try? AVCaptureDeviceInput(device: device) else {
                completion("That camera could not be opened.")
                return
            }
            session.beginConfiguration()
            session.inputs.forEach(session.removeInput)
            // Reset first so a preset the old camera supported cannot block the new one.
            session.sessionPreset = .high
            guard session.canAddInput(input) else {
                session.commitConfiguration()
                completion("That camera is not available.")
                return
            }
            session.addInput(input)
            if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
            if !session.outputs.contains(output), session.canAddOutput(output) {
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(self, queue: frameQueue)
                session.addOutput(output)
            }
            if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = false
            }
            session.commitConfiguration()
            if !session.isRunning { session.startRunning() }
            completion(nil)
        }
    }

    /// Stops capture and lets go of the device, so its light goes off.
    /// Runs in order with `use`, so the last request wins.
    func stop() {
        sessionQueue.async { [self] in
            if session.isRunning { session.stopRunning() }
            session.beginConfiguration()
            session.inputs.forEach(session.removeInput)
            session.commitConfiguration()
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = CIImage(cvPixelBuffer: buffer)
        // createCGImage copies, so the capture buffer pool is not held up.
        guard let cgImage = context.createCGImage(image, from: image.extent) else { return }
        onFrame?(cgImage)
    }
}
