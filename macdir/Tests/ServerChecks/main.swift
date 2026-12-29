import Foundation
import MacdirCore
var count = 0
func check(_ ok: @autoclosure () -> Bool, _ name: String) { if !ok() { print("FAIL: \(name)"); exit(1) }; count += 1; print("PASS: \(name)") }
check(!MacIdentity.localComputerName().isEmpty, "computer name without DNS")
func sample(_ text: String) throws -> ServerTelemetry { try ServerTelemetry.decode(Data(text.utf8)) }
let empty = try sample("{\"schema\":1}")
check(empty.cpuPercent == nil && empty.memoryUsed == nil && empty.network.isEmpty, "missing metrics unknown")
let good = try sample("{\"schema\":1,\"sampled_at\":1000,\"cpu_percent\":25,\"memory_total\":100,\"memory_available\":60,\"swap_total\":0,\"swap_free\":0,\"disk_total\":200,\"disk_free\":50}")
check(good.memoryUsed == 40 && good.diskUsed == 150 && good.swapUsed == 0, "explicit used formulas")
check(good.isFresh(now: 1090) && !good.isFresh(now: 1091) && !good.isFresh(now: 999), "90 second freshness and future rejected")
let bad = try sample("{\"schema\":1,\"cpu_percent\":101,\"memory_total\":10,\"memory_available\":11,\"disk_total\":-1,\"uptime_seconds\":\"NaN\"}")
check(bad.cpuPercent == nil && bad.memoryUsed == nil && bad.diskUsed == nil && bad.uptimeSeconds == nil, "invalid bounds unknown")
check((try? sample("{\"schema\":2}")) == nil, "schema must match")
let config = try ServerConfig.decode(Data("[{\"id\":\"example\",\"name\":\"Example\",\"target\":\"root@example.org\",\"role\":\"bot\"}]".utf8))[0]
let addressed = try ServerConfig.decode(Data("[{\"id\":\"example\",\"name\":\"Example\",\"target\":\"root@192.0.2.10\",\"role\":\"bot\",\"domain\":\"server.example.com\",\"ipAddress\":\"192.0.2.10\"}]".utf8))[0]
check(addressed.headerAddress == "server.example.com · 192.0.2.10", "domain and IP in server header")
check(config.headerAddress == "example.org", "legacy address falls back to SSH host")
check(try! config.sshArguments(specs: true).last == "python3 - bot specs", "allowlisted daily specs command")
check(try! config.sshArguments().suffix(2) == ["root@example.org", "python3 - bot"], "fixed remote command")
for target in ["-oProxyCommand=x", "root@x;id", "root@x y", "root@$(id)", "root@x\n"] {
 let c = ServerConfig(id: "a", name: "A", target: target, identityFile: nil, role: "bot")
 check((try? c.sshArguments()) == nil, "reject SSH injection")
}
check((try? ServerConfig(id: "a", name: "A", target: "root@x", identityFile: nil, role: "bot;id").sshArguments()) == nil, "reject role injection")
let macAI = ServerConfig(id: "mac-ai-fixture", name: "Mac fixture", target: "test@example.invalid", identityFile: nil, role: "mac-ai")
check(try! macAI.sshArguments().last == "python3 - mac-ai", "mac-ai read-only probe")
check(try! macAI.sshArguments(specs: true).last == "python3 - mac-ai specs", "mac-ai hardware probe")
let publicAI = ServerConfig(id: "mac-ai-fixture", name: "Mac fixture", target: "test@example.invalid", identityFile: nil, role: "mac-ai", domain: "ai.example.invalid")
check(try! publicAI.sshArguments().last == "python3 - mac-ai ai.example.invalid", "opt-in public HTTPS probe")
check(try! publicAI.sshArguments(specs: true).last == "python3 - mac-ai specs", "specs no public check")
let injectedAI = ServerConfig(id: "mac-ai-fixture", name: "Mac fixture", target: "test@example.invalid", identityFile: nil, role: "mac-ai", domain: "example.invalid;id")
check((try? injectedAI.sshArguments()) == nil, "reject domain injection")
let ai = try sample(#"{"schema":1,"temperature_celsius":null,"model_count":6,"services":[{"name":"ollama-api","state":"active"}]}"#)
check(ai.temperatureCelsius == nil && ai.modelCount == 6, "optional mac AI telemetry")
let invalidAI = try sample(#"{"schema":1,"temperature_celsius":999,"model_count":2.5}"#)
check(invalidAI.temperatureCelsius == nil && invalidAI.modelCount == nil, "invalid AI telemetry unknown")
let key = ServerConfig(id: "a", name: "A", target: "root@x", identityFile: "/local/key file", role: "agent")
check(try! key.sshArguments().contains("/local/key file"), "identity path single argument")
check(ServerSampler.classify("Permission denied: secret") == .denied && ServerSampler.classify("REMOTE HOST IDENTIFICATION HAS CHANGED!") == .hostKey && ServerSampler.classify("secret log") == .unavailable, "sanitized errors")
var state = ServerState()
state.accept(.success(good))
check(state.current(now: 1001)?.cpuPercent == 25, "success current")
state.accept(.failure(.denied))
check(state.current(now: 1002) == nil && state.lastSuccess?.cpuPercent == 25, "failure clears current retains separate last success")
let networking = try sample("{\"schema\":1,\"services\":[{\"name\":\"hermes\",\"state\":\"running\"}],\"network\":[{\"name\":\"br-a\"},{\"name\":\"lo\"},{\"name\":\"ens3\"}]}")
check(networking.preferredInterface == "ens3" && networking.services.first?.state == "running", "physical network and container running")
// Окно истории — час по времени: на 30-секундном опросе это 121 точка,
// а не «сколько успело накопиться». Раньше здесь 130 раз подавался один и
// тот же замер, поэтому проверялось только ограничение по числу точек.
var cadence = ServerState()
for index in 0..<200 {
 let time = 10_000.0 + Double(index) * 30
 let payload = "{\"schema\":1,\"sampled_at\":\(time),\"cpu_percent\":25,\"network\":[{\"name\":\"ens3\",\"rx_bytes_per_second\":100,\"tx_bytes_per_second\":200}]}"
 cadence.accept(.success(try sample(payload)))
}
check(cadence.cpuHistory.count == 121 && cadence.load(in: .hour, now: 10_000 + 199 * 30).compactMap { $0 }.count == 121, "60 minute CPU history at 30 second cadence")
var fast = ServerState()
for index in 0..<1_000 {
 let time = 50_000.0 + Double(index) * 5
 fast.accept(.success(try sample("{\"schema\":1,\"sampled_at\":\(time),\"cpu_percent\":30}")))
}
check(fast.cpuHistory.count == ServerState.historyLimit, "five second polling is capped at 720 points")
check(fast.load(in: .hour, now: 50_000 + 999 * 5).compactMap { $0 }.count <= ServerState.historyLimit, "fast history never exceeds the hour window")
var timedHistory = ServerState()
for (time, cpu) in [(1000.0, 25.0), (1030.0, 50.0), (1200.0, 75.0)] {
 let payload = "{\"schema\":1,\"sampled_at\":\(time),\"cpu_percent\":\(cpu),\"network\":[{\"name\":\"ens3\",\"rx_bytes_per_second\":100,\"tx_bytes_per_second\":200}]}"
 timedHistory.accept(.success(try sample(payload)))
}
check(timedHistory.load(in: .minute, now: 1200).compactMap { $0?.percent } == [75], "one minute selects timestamp not index")
check(timedHistory.load(in: .fiveMinutes, now: 1200).compactMap { $0?.percent } == [25, 50, 75], "five minutes retains measured points")
check(timedHistory.traffic(in: .minute, now: 1200).compactMap { $0?.received } == [100], "network window uses sample time")
let loadPoints = timedHistory.load(in: .fiveMinutes, now: 1200).compactMap { $0 }
check(!loadPoints[2].follows(loadPoints[1]), "poll gap never connects")
timedHistory.accept(.failure(.timeout))
check(timedHistory.current(now: 1201) == nil && timedHistory.load(in: .hour, now: 1201).last! == nil, "failed poll leaves honest gap")
var interfaces = ServerState()
for (time, rx) in [(1000, 300), (1030, 301)] {
 let payload = "{\"schema\":1,\"sampled_at\":\(time),\"network\":[{\"name\":\"ens3\",\"rx_bytes_per_second\":100},{\"name\":\"br0\",\"rx_bytes_per_second\":\(rx)}]}"
 interfaces.accept(.success(try sample(payload)))
}
check(interfaces.traffic(for: "br0", in: .fiveMinutes, now: 1030).compactMap { $0?.received } == [300, 301], "selected secondary interface has measured history")
check(interfaces.traffic(for: "ens3", in: .fiveMinutes, now: 1030).compactMap { $0?.received } == [100, 100], "preferred interface history remains isolated")
interfaces.accept(.failure(.timeout))
check(interfaces.traffic(for: "br0", in: .fiveMinutes, now: 1031).last! == nil, "failed sample breaks selected-interface line")
check(interfaces.traffic(for: "not-measured", in: .hour, now: 1031).isEmpty, "unknown interface never borrows another interface")
let output = try BoundedServerProcess.run(executable: "/bin/cat", arguments: [], input: Data("fixture".utf8))
check(String(decoding: output.stdout, as: UTF8.self) == "fixture", "process stdin drained")
let start = ProcessInfo.processInfo.systemUptime
let timed = try? BoundedServerProcess.run(executable: "/bin/sh", arguments: ["-c", "trap '' TERM; while :; do :; done"], input: Data(), timeout: 0.1)
check(timed == nil && ProcessInfo.processInfo.systemUptime - start < 4, "terminate then kill bounded local fixture")
let flooded = try? BoundedServerProcess.run(executable: "/usr/bin/yes", arguments: [], input: Data())
check(flooded == nil, "output capped")
check(MacIdentity.validAddress("192.168.1.5") == "192.168.1.5", "Mac IPv4 literal")
check(MacIdentity.validAddress("2001:db8::5") == "2001:db8::5", "Mac IPv6 literal")
for value in ["", "example.org", "999.1.1.1", "1.2.3", "::gg", "1.2.3.4\n", "1.2.3.4\0junk", "fe80::1%en0", "127.0.0.1", "::1", "0.0.0.0", "::", "::ffff:127.0.0.1"] {
 check(MacIdentity.validAddress(value) == nil, "reject malformed/unspecified/loopback IP")
}
let addresses = ["en0": ["192.168.1.5", "2001:db8::5", "127.0.0.1", "bad"], "utun3": ["10.0.0.2"]]
check(MacIdentity.internalText(addresses, interface: "en0") == "en0 · 192.168.1.5 · 2001:db8::5", "selected interface IPv4 and IPv6")
check(MacIdentity.internalText(addresses, interface: "utun3") == "utun3 · 10.0.0.2", "selection changes immediately without previous interface")
check(MacIdentity.internalText(addresses, interface: "en9") == "en9 · Недоступен", "unknown interface explicit unavailable")
check(MacIdentity.computerName(localized: nil, fallback: "mac.local") == "mac.local", "computer name fallback")
check(MacIdentity.computerName(localized: "Mac Studio", fallback: "mac.local") == "Mac Studio", "localized computer name")
check(MacIdentity.externalAddress(Data(#"{"ip":"2001:db8::5"}"#.utf8), status: 200) == "2001:db8::5", "external JSON validated IPv6")
for payload in [#"{"ip":"bad"}"#, #"{}"#, #"{"ip":"127.0.0.1"}"#, "broken"] {
 check(MacIdentity.externalAddress(Data(payload.utf8), status: 200) == nil, "invalid external response clears value")
}
check(MacIdentity.externalAddress(Data(#"{"ip":"1.2.3.4"}"#.utf8), status: 500) == nil, "HTTP failure unavailable")
let hardware = try sample(#"{"schema":1,"sampled_at":1000,"cpu_count":4,"memory_total":8589934592,"disk_total":85899345920}"#)
check(hardware.cpuCount == 4, "logical CPU count decoded")
check(empty.cpuCount == nil, "legacy payload CPU count unknown")
for value in ["null", "0", "-1", "1.5", "true", "\"4\""] {
 let invalid = try sample("{\"schema\":1,\"cpu_count\":\(value)}")
 check(invalid.cpuCount == nil, "invalid logical CPU count unknown")
}
check(ServerTelemetry.hardwareSummary(hardware) == "vCPU 4 · RAM 8.0 GiB · Диск / 80.0 GiB", "hardware header totals in binary GiB")
check(ServerTelemetry.hardwareSummary(empty) == "vCPU Н/Д · RAM Н/Д · Диск / Н/Д", "missing hardware unknown")
var hardwareState = ServerState()
hardwareState.accept(.success(hardware))
check(ServerTelemetry.hardwareSummary(hardwareState.current(now: 1091)) == "vCPU Н/Д · RAM Н/Д · Диск / Н/Д", "stale hardware unknown")
hardwareState.accept(.failure(.timeout))
check(ServerTelemetry.hardwareSummary(hardwareState.current(now: 1001)) == "vCPU Н/Д · RAM Н/Д · Диск / Н/Д", "failed hardware unknown")
let cacheURL = FileManager.default.temporaryDirectory.appendingPathComponent("macdir-hardware-\(UUID().uuidString).json")
var cache = ServerHardwareCache(url: cacheURL)
check(cache.needsRefresh(config, now: 1000), "first hardware fetch due")
var specCalls = 0
for now in stride(from: 1000.0, to: 87400.0, by: 30.0) {
 if cache.needsRefresh(config, now: now) { specCalls += 1; cache.record(config, sample: hardware, now: now) }
}
check(specCalls == 1, "30s polling requests specs once before 24h")
cache.record(config, sample: hardware, now: 1000)
check(!cache.needsRefresh(config, now: 87399) && cache.needsRefresh(config, now: 87400), "hardware successful 24h TTL")
cache = ServerHardwareCache(url: cacheURL)
check(!cache.needsRefresh(config, now: 2000), "hardware TTL persisted")
check(cache.needsRefresh(addressed, now: 2000), "hardware cache isolated by target")
cache.record(config, sample: nil, now: 87400)
check(!cache.needsRefresh(config, now: 87401) && cache.needsRefresh(config, now: 89200), "failed hardware 30min retry")
check(cache.snapshot(config)?.cpuCount == 4 && cache.measuredAt(config) == 1000, "failure retains dated hardware")
check(cache.label(config, now: 87401).contains("устарели"), "stale cache explicit label")
try Data("broken".utf8).write(to: cacheURL)
cache = ServerHardwareCache(url: cacheURL)
check(cache.needsRefresh(config, now: 1000) && cache.snapshot(config) == nil, "malformed cache unknown and due")
// Страна сервера: ответ принимается только для спрошенного адреса, флаг — только из ISO-кода.
let geoJSON = "{\"ip\":\"88.214.54.180\",\"country\":\"Netherlands\",\"country_code\":\"NL\"}"
check(ServerGeoRules.decode(Data(geoJSON.utf8), status: 200, address: "88.214.54.180", now: 1_000)?.label == "🇳🇱 Netherlands", "server country and flag")
check(ServerGeoRules.decode(Data(geoJSON.utf8), status: 200, address: "1.1.1.1", now: 1_000) == nil, "answer for another address is rejected")
check(ServerGeoRules.decode(Data("{\"ip\":\"88.214.54.180\",\"country\":\"Netherlands\",\"country_code\":\"ZZ\"}".utf8), status: 200, address: "88.214.54.180", now: 1_000)?.flag == nil, "unknown ISO code never becomes a flag")
check(ServerGeoRules.isLookupAllowed("10.0.0.5") == false && ServerGeoRules.isLookupAllowed("192.168.1.1") == false
      && ServerGeoRules.isLookupAllowed("fe80::1") == false && ServerGeoRules.isLookupAllowed("88.214.54.180"), "private addresses are never requested")
check(ServerGeoRules.isFresh(ServerGeo(address: "1.1.1.1", country: "X", countryCode: "DE", checkedAt: 0), now: 86_399)
      && !ServerGeoRules.isFresh(ServerGeo(address: "1.1.1.1", country: "X", countryCode: "DE", checkedAt: 0), now: 86_401), "country cache lasts a day")
check(ServerGeo.manual(address: "1.2.3.4", countryCode: "DE")?.label == "🇩🇪 Германия", "manual country is localized and flagged")
check(ServerGeo.manual(address: "1.2.3.4", countryCode: "de") == nil, "manual country needs an uppercase ISO code")
check(ServerGeo.manual(address: "1.2.3.4", countryCode: "ZZ") == nil, "unknown ISO code is not accepted manually")
print("\(count) server checks passed")
