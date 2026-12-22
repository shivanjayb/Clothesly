// main.swift <face photo> <body photo>
//
// Reads two photos with the app's own Vision code on a Mac. The iPhone simulator
// can't show whether that code works: Vision finds a different face there each time,
// and no body at all.
import Foundation
import ImageIO

func photo(_ path: String) -> CGImage {
  let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)!
  return CGImageSourceCreateImageAtIndex(source, 0, nil)!
}

let face = photo(CommandLine.arguments[1])
print("Face photo is \(face.width)x\(face.height)")
var failed = false
for look in 1...6 {
  let found = try PhotoPoints.face(face)
  func middle(_ key: String) -> Double {
    let points = found[key] as? [Double] ?? []
    let ys = stride(from: 1, to: points.count, by: 2).map { points[$0] }
    return ys.reduce(0, +) / Double(max(ys.count, 1))
  }
  let contour = found["contour"] as? [Double] ?? []
  let chin = stride(from: 1, to: contour.count, by: 2).map { contour[$0] }.max() ?? 0
  let (brow, mouth) = ((middle("leftBrow") + middle("rightBrow")) / 2, middle("lips"))
  print("Look \(look): steady \(found["steady"] ?? true), faces \(found["count"] ?? 0), brow \(brow), mouth \(mouth), chin \(chin)")
  // Where ML Kit, on Android, finds them in the same photo.
  if abs(brow - 222) > 15 || abs(mouth - 315) > 15 || abs(chin - 364) > 20 { failed = true }
}

let body = try PhotoPoints.body(photo(CommandLine.arguments[2]))
var middle = (x: 0.0, y: 0.0) // of the four joints, so the middle of the body
for joint in ["leftShoulder", "rightShoulder", "leftHip", "rightHip"] {
  let at = body[joint] as? [Double] ?? []
  print("\(joint): \(at)")
  if at.count == 2 { middle = (middle.x + at[0] / 4, middle.y + at[1] / 4) } else { failed = true }
}
// The outline has to cover the middle of the body and leave out the corner.
let (mask, width, height) = (body["mask"] as? Data ?? Data(), body["maskWidth"] as? Int ?? 0, body["maskHeight"] as? Int ?? 0)
print("Outline is \(width)x\(height)")
if width > 0, mask.count == width * height {
  let inside = mask[Int(middle.y * Double(height)) * width + Int(middle.x * Double(width))]
  print("Outline in the middle \(inside), in the corner \(mask[0])")
  if inside < 128 || mask[0] >= 128 { failed = true }
} else {
  failed = true
}
exit(failed ? 1 : 0)
