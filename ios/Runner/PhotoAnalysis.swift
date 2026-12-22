import CoreGraphics
import Flutter

/// Hands photos from Dart to `PhotoPoints` and the points back again.
enum PhotoAnalysis {
  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "clothesly/photo_analysis", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        let read: (CGImage) throws -> [String: Any]
        switch call.method {
        case "face": read = PhotoPoints.face
        case "body": read = PhotoPoints.body
        default: return result(FlutterMethodNotImplemented)
        }
        guard let photo = image(from: call.arguments) else {
          return result(FlutterError(code: "photo", message: "No photo", details: nil))
        }
        DispatchQueue.global(qos: .userInitiated).async {
          let reply: Any
          do {
            reply = try read(photo).mapValues { value -> Any in
              if let mask = value as? Data { return FlutterStandardTypedData(bytes: mask) }
              return value
            }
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
}
