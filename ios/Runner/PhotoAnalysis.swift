import CoreGraphics
import CoreML
import Flutter
import Vision

/// Finds the points of a face, or the outline of a body, with Apple's Vision
/// framework. Everything runs on the phone. Dart turns the points into shapes.
enum PhotoAnalysis {
  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "clothesly/photo_analysis", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        let read: (CGImage) throws -> [String: Any]
        switch call.method {
        case "face": read = face
        case "body": read = body
        default: return result(FlutterMethodNotImplemented)
        }
        guard let photo = image(from: call.arguments) else {
          return result(FlutterError(code: "photo", message: "No photo", details: nil))
        }
        DispatchQueue.global(qos: .userInitiated).async {
          let reply: Any
          do {
            reply = try read(photo)
          } catch {
            reply = FlutterError(code: "photo", message: error.localizedDescription, details: nil)
          }
          DispatchQueue.main.async { result(reply) }
        }
      }
  }

  private static func image(from arguments: Any?) -> CGImage? {
    guard let map = arguments as? [String: Any],
      let rgba = (map["rgba"] as? FlutterStandardTypedData)?.data,
      let width = map["width"] as? Int, let height = map["height"] as? Int,
      width > 0, height > 0, rgba.count >= width * height * 4,
      let provider = CGDataProvider(data: rgba as CFData)
    else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  private static func face(_ photo: CGImage) throws -> [String: Any] {
    let request = VNDetectFaceLandmarksRequest()
    try useSimulatorProcessor(request)
    try VNImageRequestHandler(cgImage: photo, options: [:]).perform([request])
    let faces = (request.results ?? []).sorted { $0.boundingBox.width > $1.boundingBox.width }
    guard let first = faces.first else { return ["count": 0] }

    let size = CGSize(width: photo.width, height: photo.height)
    // Vision counts up from the bottom; Dart counts down from the top.
    func points(_ region: VNFaceLandmarkRegion2D?) -> [Double] {
      (region?.pointsInImage(imageSize: size) ?? []).flatMap { [Double($0.x), Double(size.height - $0.y)] }
    }
    let marks = first.landmarks
    return [
      // People far behind don't count.
      "count": faces.filter { $0.boundingBox.width * 2 > first.boundingBox.width }.count,
      "contour": points(marks?.faceContour),
      "leftBrow": points(marks?.leftEyebrow),
      "rightBrow": points(marks?.rightEyebrow),
      "lips": points(marks?.outerLips),
      "leftEye": points(marks?.leftEye),
      "rightEye": points(marks?.rightEye),
    ]
  }

  private static func body(_ photo: CGImage) throws -> [String: Any] {
    let pose = VNDetectHumanBodyPoseRequest()
    let cut = VNGeneratePersonSegmentationRequest()
    cut.qualityLevel = .accurate
    cut.outputPixelFormat = kCVPixelFormatType_OneComponent8
    try useSimulatorProcessor(pose, cut)
    try VNImageRequestHandler(cgImage: photo, options: [:]).perform([pose, cut])
    guard let person = pose.results?.first, let mask = cut.results?.first?.pixelBuffer else { return [:] }

    func joint(_ name: VNHumanBodyPoseObservation.JointName) -> [Double] {
      guard let at = try? person.recognizedPoint(name), at.confidence > 0.3 else { return [] }
      return [Double(at.location.x), Double(1 - at.location.y)]
    }
    let arms = joint(.leftElbow) + joint(.rightElbow) + joint(.leftWrist) + joint(.rightWrist)
    return [
      "leftShoulder": joint(.leftShoulder),
      "rightShoulder": joint(.rightShoulder),
      "leftHip": joint(.leftHip),
      "rightHip": joint(.rightHip),
      "arms": arms,
      "mask": FlutterStandardTypedData(bytes: bytes(of: mask)),
      "maskWidth": CVPixelBufferGetWidth(mask),
      "maskHeight": CVPixelBufferGetHeight(mask),
    ]
  }

  /// The simulator has no Neural Engine, so Vision has to be told to use the CPU.
  private static func useSimulatorProcessor(_ requests: VNRequest...) throws {
    #if targetEnvironment(simulator)
      guard #available(iOS 17.0, *) else { return }
      for request in requests {
        for (stage, devices) in try request.supportedComputeStageDevices {
          let cpu = devices.first { if case .cpu = $0 { return true } else { return false } }
          if let cpu { request.setComputeDevice(cpu, for: stage) }
        }
      }
    #endif
  }

  /// The mask without the padding at the end of each row.
  private static func bytes(of mask: CVPixelBuffer) -> Data {
    CVPixelBufferLockBaseAddress(mask, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(mask) else { return Data() }
    let (width, stride) = (CVPixelBufferGetWidth(mask), CVPixelBufferGetBytesPerRow(mask))
    var out = Data(capacity: width * CVPixelBufferGetHeight(mask))
    for row in 0..<CVPixelBufferGetHeight(mask) {
      out.append(base.advanced(by: row * stride).assumingMemoryBound(to: UInt8.self), count: width)
    }
    return out
  }
}
