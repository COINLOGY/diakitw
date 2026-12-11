import Foundation
@main struct FeedCheck056 {
 static func main() throws {
  let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
  let manifestData = try Data(contentsOf: URL(fileURLWithPath: "manifest.json"))
  let manifest = try JSONSerialization.jsonObject(with: manifestData) as! [String: Any]
  let rows = manifest["platforms"] as! [[String: Any]]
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
  // Канал берётся из самой ленты: обычный выпуск публикуется в stable, предрелиз
  // — в preview. Прежняя редакция требовала только preview и падала на релизе.
  let root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
  let releases = root["releases"] as! [[String: Any]]
  let current = releases.first { ($0["version"] as? String) == cv && ($0["build"] as? Int) == cb }!
  let channel = current["channel"] as! String
  precondition(["stable", "preview"].contains(channel), "канал текущей записи")
  let other = channel == "stable" ? "preview" : "stable"

  for platform in ["macos-arm64", "macos-x86_64"] {
   // Лента линии 1.1.x содержит только текущий выпуск: записи 0.5.x сняты,
   // поэтому клиент прошлой версии видит ровно эту запись в её канале.
   let offered = try UpdateContract.select(data, channel: channel, platform: platform, current: "0.5.5", currentBuild: 55)
   precondition(offered?.version == cv && offered?.build == cb)
   // Обновлятор принимает только каноническое имя файла: без «unsigned».
   precondition(offered?.url.lastPathComponent == "diakitw-\(cv)-\(platform).dmg")
   precondition(offered?.size == expected[platform]!.0 && offered?.sha256 == expected[platform]!.1)
   // Второго канала у записи нет: в противоположном канале предложения быть не должно.
   let second = try UpdateContract.select(data, channel: other, platform: platform, current: "0.5.5", currentBuild: 55)
   precondition(second == nil, "запись не должна дублироваться в двух каналах")
   let oldVersion = try UpdateContract.select(data, channel: channel, platform: platform, current: "1.0.2", currentBuild: 102)
   let sameVersion = try UpdateContract.select(data, channel: channel, platform: platform, current: cv, currentBuild: cb)
   precondition(oldVersion?.version == cv)
   precondition(sameVersion == nil, "текущая версия не предлагает себя же")
  }
  for platform in ["windows-x64", "linux-x64"] {
   let offered = try UpdateContract.select(data, channel: channel, platform: platform, current: "0.5.5", currentBuild: 55)
   precondition(offered?.version == cv && offered?.build == cb)
   let second = try UpdateContract.select(data, channel: other, platform: platform, current: "0.5.5", currentBuild: 55)
   precondition(second == nil)
  }
  for platform in ["android", "ios-unsigned"] {
   let offered = try UpdateContract.select(data, channel: channel, platform: platform, current: "0.5.4", currentBuild: 54)
   precondition(offered == nil, "iOS и Android не должны предлагаться из v1")
  }
  print("PASS: v1 \(cv)/\(cb) channel=\(channel) canonical names for macOS and desktop, no Android/iOS offer")
 }
}
