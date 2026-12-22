import CoreGraphics
import CoreML
import Foundation
import Vision

/// Finds the points of a face, or the outline of a body, with Apple's Vision
/// framework. Everything runs on the phone. Dart turns the points into shapes.
///
/// Nothing here needs Flutter, so `.github/scripts/photos` can run it on a Mac.
enum PhotoPoints {
  static func face(_ photo: CGImage) throws -> [String: Any] {
    let faces = try look(at: photo)
    guard let first = faces.first else { return ["count": 0] }
    guard let again = try look(at: photo).first, agree(first, again) else { return ["count": 1, "steady": false] }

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

  private static func look(at photo: CGImage) throws -> [VNFaceObservation] {
    let request = VNDetectFaceLandmarksRequest()
    try VNImageRequestHandler(cgImage: photo, options: [:]).perform([request])
    return (request.results ?? []).sorted { $0.boundingBox.width > $1.boundingBox.width }
  }

  /// Two looks at one photo have to find the same face. When they don't, the
  /// points are noise, and a reading made from them would be a guess.
  private static func agree(_ a: VNFaceObservation, _ b: VNFaceObservation) -> Bool {
    let unit = CGSize(width: 1, height: 1)
    let p = a.landmarks?.allPoints?.pointsInImage(imageSize: unit) ?? []
    let q = b.landmarks?.allPoints?.pointsInImage(imageSize: unit) ?? []
    guard !p.isEmpty, p.count == q.count else { return false }
    return zip(p, q).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < a.boundingBox.width * 0.03 }
  }

  static func body(_ photo: CGImage) throws -> [String: Any] {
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
      "mask": bytes(of: mask),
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
