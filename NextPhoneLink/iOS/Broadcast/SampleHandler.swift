import ReplayKit
import Network
import CoreImage
import CoreMedia
import ImageIO
import CryptoKit
import Foundation

// All socket state is owned by queue. Only one sample is retained at a time,
// and only after mutual authentication. No frame files or audio buffers.
final class SampleHandler: RPBroadcastSampleHandler {
    private let queue = DispatchQueue(label: "NextPhoneLink.broadcast")
    private let gate = DispatchSemaphore(value: 1)
    private let ci = CIContext(options: [.cacheIntermediates: false])
    private let color = CGColorSpace(name: CGColorSpace.sRGB)!
    private var listener: NWListener?
    private var peer: NWConnection?
    private var secret: SymmetricKey?
    private var streamKey: SymmetricKey?
    private var sequence: UInt64 = 0
    private var lastFrame: CFAbsoluteTime = 0
    private var active = false
    private var authenticated = false
    private var sending = false
    private var paused = false
    private var ended = false
    private var deadline: DispatchWorkItem?
    private var handshakeStage = "starting listener"
    private var firstFrameSent = false
    private var frameDeadline: DispatchWorkItem?
    private func failure(_ reason: String) -> NSError {
        NSError(domain: "NextPhoneLink.Broadcast", code: 1, userInfo: [NSLocalizedDescriptionKey: reason])
    }
    override func broadcastStarted(withSetupInfo setupInfo: [String : NSObject]?) {
        queue.async {
            do {
                self.secret = try MirrorSession.consume()
                self.active = true
                let params = NWParameters.tcp
                params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 47834)
                let listener = try NWListener(using: params)
                self.listener = listener
                listener.stateUpdateHandler = { [weak self] state in
                    switch state {
                    case .ready: self?.handshakeStage = "USB listener ready; waiting for Windows"
                    case .failed(let error): self?.end("USB broadcast unavailable: " + error.localizedDescription)
                    case .waiting(let error): self?.handshakeStage = "listener waiting: " + error.localizedDescription
                    default: break
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
                listener.start(queue: self.queue)
                let deadline = DispatchWorkItem { [weak self] in
                    if let self, !self.authenticated { self.end("Windows connection timed out: " + self.handshakeStage + ". Open Live USB on Windows and prepare again.") }
                }
                self.deadline = deadline
                self.queue.asyncAfter(deadline: .now() + 90, execute: deadline)
            } catch { self.end(error.localizedDescription) }
        }
    }
    private func accept(_ c: NWConnection) {
        guard active, !ended, peer == nil, let key = secret else { c.cancel(); return }
        peer = c
        handshakeStage = "USB tunnel opened; waiting for authentication"
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self, let c, self.peer === c else { return }
            switch state {
            case .failed, .cancelled:
                if self.authenticated { self.end("Windows USB mirror disconnected.") }
                else { self.peer = nil; c.cancel() }
            default: break
            }
        }
        c.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 5) { [weak self, weak c] in
            guard let self, let c, self.peer === c, !self.authenticated else { return }
            self.peer = nil; c.cancel()
        }
        c.receive(minimumIncompleteLength: 64, maximumLength: 64) { [weak self, weak c] data, _, _, error in
            guard let self, let c, self.peer === c else { return }
            guard error == nil, let data, data.count == 64 else { self.handshakeStage = "Incomplete Windows authentication message"; self.peer = nil; c.cancel(); return }
            let challenge = Data(data.prefix(32))
            let proof = Data(data.suffix(32))
            guard HMAC<SHA256>.isValidAuthenticationCode(proof, authenticating: Data("NPL-client".utf8) + challenge, using: key) else {
                self.handshakeStage = "Pairing authentication mismatch"; self.peer = nil; c.cancel(); return
            }
            let response = Data(HMAC<SHA256>.authenticationCode(for: Data("NPL-server".utf8) + challenge, using: key))
            self.streamKey = SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: Data("NPL-stream".utf8) + challenge, using: key)))
            self.sequence = 0
            c.send(content: response, completion: .contentProcessed { [weak self, weak c] error in
                guard let self, let c, self.peer === c, !self.ended else { return }
                if let error { self.end(error.localizedDescription); return }
                MirrorSession.revoke()
                self.authenticated = true
                self.handshakeStage = "Authenticated; waiting for video samples"
                let first = DispatchWorkItem { [weak self] in
                    if let self, !self.firstFrameSent, !self.ended { self.end("Windows authenticated, but no video frames were delivered.") }
                }
                self.frameDeadline = first
                self.queue.asyncAfter(deadline: .now() + 20, execute: first)
                self.deadline?.cancel()
                self.deadline = nil
                self.listener?.cancel()
                self.listener = nil
                // A read is kept outstanding to detect peer closure promptly.
                c.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] _, _, _, _ in
                    self?.end("Windows USB mirror closed.")
                }
            })
        }
    }
    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video, gate.wait(timeout: .now()) == .success else { return }
        queue.async {
            defer { self.gate.signal() }
            guard self.active, !self.ended, !self.paused, self.authenticated, !self.sending,
                  let c = self.peer, let key = self.streamKey,
                  let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard now - self.lastFrame >= 1.0/20.0 else { return }
            self.lastFrame = now
            autoreleasepool {
                var image = CIImage(cvPixelBuffer: pixels)
                if let number = CMGetAttachment(sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber,
                   let orientation = CGImagePropertyOrientation(rawValue: number.uint32Value) { image = image.oriented(orientation) }
                let extent = image.extent
                guard extent.width > 0, extent.height > 0 else { return }
                let scale = min(1, 900/min(extent.width, extent.height))
                image = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
                    .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                guard let jpeg = self.ci.jpegRepresentation(of: image, colorSpace: self.color, options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.74]),
                      jpeg.count <= 2*1024*1024 else { return }
                do {
                    self.sequence += 1
                    var seq = self.sequence.bigEndian
                    let aad = withUnsafeBytes(of: &seq) { Data($0) }
                    guard let sealed = try AES.GCM.seal(jpeg, using: key, authenticating: aad).combined else { return }
                    var size = UInt32(sealed.count).bigEndian
                    var packet = withUnsafeBytes(of: &size) { Data($0) }
                    packet.append(sealed)
                    self.sending = true
                    c.send(content: packet, completion: .contentProcessed { [weak self] error in
                        guard let self else { return }
                        self.sending = false
                        if let error { self.end(error.localizedDescription) }
                        else if !self.firstFrameSent { self.firstFrameSent = true; self.frameDeadline?.cancel(); self.frameDeadline = nil }
                    })
                } catch { self.end("Frame encryption failed.") }
            }
        }
    }
    override func broadcastPaused() { queue.async { self.paused = true } }
    override func broadcastResumed() { queue.async { self.paused = false } }
    override func broadcastFinished() { queue.async { self.cleanup() } }
    private func cleanup() {
        ended = true; active = false; authenticated = false
        frameDeadline?.cancel(); frameDeadline = nil
        deadline?.cancel(); deadline = nil
        listener?.cancel(); listener = nil
        let c = peer; peer = nil; c?.cancel()
        secret = nil; streamKey = nil
    }
    private func end(_ reason: String) {
        guard !ended else { return }
        cleanup()
        finishBroadcastWithError(failure(reason))
    }
}
