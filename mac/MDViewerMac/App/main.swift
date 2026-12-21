import AppKit

let mainEntered = Date()
let app = NSApplication.shared
// WebContent 프로세스 기동이 첫 렌더의 가장 큰 비용이라 가능한 한 일찍 예열을 시작한다.
_ = TimingLog.processStart
ViewerEnvironment.shared.prepare()
TimingLog.append(String(format: "[mdview] launch→main=%.1fms main→prepared=%.1fms", mainEntered.timeIntervalSince(TimingLog.processStart) * 1000, Date().timeIntervalSince(mainEntered) * 1000))
let delegate = AppDelegate()
app.delegate = delegate
app.run()
