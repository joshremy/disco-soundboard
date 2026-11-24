// Disco self-test: exercises the pieces that don't need a window.
//   scripts/selftest.sh <folder-of-audio-files>
import Foundation

var failures = 0
func check(_ condition: Bool, _ message: String) {
    if condition { print("  ✓ \(message)") } else { print("  ✗ \(message)"); failures += 1 }
}

// MARK: HTTP parsing
print("HTTP parsing")
do {
    let raw = "GET /api/sounds/Big%20Applause/trigger?x=1 HTTP/1.1\r\nHost: mac\r\n\r\n"
    let req = try HTTPRequest.parse(Data(raw.utf8))
    check(req?.method == "GET", "method")
    check(req?.pathComponents == ["api", "sounds", "Big Applause", "trigger"], "percent-decoded path components: \(req?.pathComponents ?? [])")
    check(req?.query["x"] == "1", "query")
    let partial = try HTTPRequest.parse(Data("POST /api/stop-all HTTP/1.1\r\nContent-Length: 5\r\n\r\nab".utf8))
    check(partial == nil, "waits for the rest of the body")
    let full = try HTTPRequest.parse(Data("POST /api/stop-all HTTP/1.1\r\nContent-Length: 5\r\n\r\nabcde".utf8))
    check(full?.body.count == 5, "reads the body")
    check(full?.pathComponents == ["api", "stop-all"], "post path")
} catch {
    check(false, "parse threw \(error)")
}

// MARK: Key names
print("Key names")
check(KeyboardLayout.keyCode(named: "Q") == 12, "Q")
check(KeyboardLayout.keyCode(named: "f1") == 122, "F1")
check(KeyboardLayout.keyCode(named: "space") == 49, "space")
check(KeyboardLayout.keyCode(named: "Num 5") == 87, "Num 5")
check(KeyboardLayout.keyCode(named: "num5") == 87, "num5")
check(KeyboardLayout.keyCode(named: "1") == 18, "1 (main row)")
check(KeyboardLayout.keyCode(named: "-") == 27, "minus")
check(KeyboardLayout.keyCode(named: "code12") == 12, "raw key code")
check(KeyboardLayout.name(for: 87) == "Num 5", "name for keypad 5")
check(!KeyboardLayout.isAssignable(53), "escape is reserved")
check(!KeyboardLayout.isAssignable(51) && KeyboardLayout.isStopKey(51), "delete is reserved and stops all")
check(KeyboardLayout.isAssignable(117), "forward delete stays assignable")
check(abs(KeyboardLayout.layoutWidth - 22.92) < 0.01, "full-size layout is 23 keys wide")
check(!KeyboardLayout.isAssignable(56), "shift is not assignable")

// MARK: Import every file in the folder
let args = CommandLine.arguments
if args.count > 1 {
    let inputs = args.dropFirst().map { URL(fileURLWithPath: $0) }
    let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory()).appendingPathComponent("disco-selftest-\(UUID().uuidString)")
    let files = AudioImporter.expand(inputs)
    print("Import (\(files.count) files, ffmpeg: \(FFmpeg.locate()?.path ?? "none"))")
    let semaphore = DispatchSemaphore(value: 0)
    Task {
        for file in files {
            let dest = out.appendingPathComponent(file.lastPathComponent)
            let started = Date()
            do {
                let result = try await AudioImporter.importAudio(from: file, into: dest)
                let peaks = WaveformBuilder.load(from: dest) ?? []
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                let ok = result.duration > 1.5 && result.duration < 2.5 && peaks.count == WaveformBuilder.binCount && (peaks.max() ?? 0) > 0.1
                check(ok, String(format: "%-16@ → %-22@ %.2fs %dHz %dch peaks:%d max:%.2f (%dms)",
                                 file.lastPathComponent as NSString, result.formatDescription as NSString,
                                 result.duration, Int(result.sampleRate), result.channels, peaks.count, peaks.max() ?? 0, ms))
            } catch {
                check(false, "\(file.lastPathComponent): \(error.localizedDescription)")
            }
        }
        semaphore.signal()
    }
    semaphore.wait()
    try? FileManager.default.removeItem(at: out)
}

print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)
