import Foundation
@main struct FeedCheck056 {
 static func main() throws {
  let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
  let manifestData = try Data(contentsOf: URL(fileURLWithPath: "manifest.json"))
  let manifest = try JSONSerialization.jsonObject(with: manifestData) as! [String: Any]
  let rows = manifest["platforms"] as! [[String: Any]]
  let channel = manifest["prerelease"] as! Bool ? "preview" : "stable"
  let other = channel == "stable" ? "preview" : "stable"
  func row(_ id: String) -> [String: Any] { rows.first { $0["id"] as? String == id }! }
  func details(_ id: String) -> (Int, String) {
   let r = row(id)
   return (r["size_bytes"] as! Int, r["sha256"] as! String)
  }
  let cur = row("mac-silicon")
  let cv = cur["version"] as! String
  let cb = cur["build"] as! Int
  let expected: [String: (Int, String)] = [
   "macos-arm64": details("mac-silicon"),
   "macos-x86_64": details("mac-intel")
  ]
  for platform in ["macos-arm64", "macos-x86_64"] {
   // Лента линии 1.1.x содержит только текущий предрелиз: записи 0.5.x сняты
   // вместе с прежними выпусками, поэтому stable-клиент предложения не получает.
   let stable = try UpdateContract.select(data, channel: other, platform: platform, current: "0.5.4", currentBuild: 54)
   precondition(stable == nil)
   let preview = try UpdateContract.select(data, channel: channel, platform: platform, current: "0.5.5", currentBuild: 55)
   precondition(preview?.version == cv && preview?.build == cb)
   // Обновлятор принимает только каноническое имя файла: без «unsigned».
   precondition(preview?.url.lastPathComponent == "diakitw-\(cv)-\(platform).dmg")
   precondition(preview?.size == expected[platform]!.0 && preview?.sha256 == expected[platform]!.1)
   let oldPreview = try UpdateContract.select(data, channel: channel, platform: platform, current: "1.0.2", currentBuild: 102)
   let currentPreview = try UpdateContract.select(data, channel: channel, platform: platform, current: cv, currentBuild: cb)
   precondition(oldPreview?.version == cv)
   precondition(currentPreview == nil)
  }
  for platform in ["windows-x64", "linux-x64"] {
   let preview = try UpdateContract.select(data, channel: channel, platform: platform, current: "0.5.5", currentBuild: 55)
   precondition(preview?.version == cv && preview?.build == cb)
   let stable = try UpdateContract.select(data, channel: other, platform: platform, current: "0.5.5", currentBuild: 55)
   precondition(stable == nil)
  }
  for platform in ["android", "ios-unsigned"] {
   let preview = try UpdateContract.select(data, channel: "preview", platform: platform, current: "0.5.5", currentBuild: 55)
   precondition(preview == nil)
   let stable = try UpdateContract.select(data, channel: "stable", platform: platform, current: "0.5.4", currentBuild: 54)
   precondition(stable == nil)
  }
  print("PASS: v1 \(channel) \(cv)/\(cb) canonical names for macOS and desktop, no Android/iOS offer")
 }
}
