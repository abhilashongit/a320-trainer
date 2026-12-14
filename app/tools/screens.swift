// Draws FlyByWire's cockpit displays with the system's WebKit and hands the pixels to the 3D app.
// Each display is one off-screen web view that talks to the systems process over local UDP.
//
// a320_screens --site <dir> --out <dir> [--port 47320] [--parent <pid>] [--dump <seconds>]
import AppKit
import WebKit

struct Spec {
    let name: String; let page: String; let index: Int; let w: Int; let h: Int; let fps: Double
    /// one page may draw several screens side by side: their names, left to right
    var screens: [String] = []
    var outputs: [String] { screens.isEmpty ? [name] : screens }
}

// names match the material names of the screens in the cockpit model
let specs = [
    Spec(name: "PFD_L", page: "PFD", index: 1, w: 768, h: 768, fps: 20),
    Spec(name: "PFD_R", page: "PFD", index: 2, w: 768, h: 768, fps: 10),
    Spec(name: "SCREEN_ISIS", page: "ISIS", index: 1, w: 512, h: 512, fps: 10),
    Spec(name: "SCREEN_CLOCK", page: "Clock", index: 1, w: 256, h: 256, fps: 4),
    Spec(name: "FCU", page: "FCU", index: 1, w: 1280, h: 640, fps: 10),
    Spec(name: "RMP", page: "RMP", index: 1, w: 432, h: 512, fps: 8),
    Spec(name: "XPDR", page: "ATC", index: 1, w: 316, h: 128, fps: 8),
    Spec(name: "RTPI", page: "RTPI", index: 1, w: 338, h: 128, fps: 4),
    Spec(name: "BAT", page: "BAT", index: 1, w: 256, h: 128, fps: 5),
    // one flight management system draws both MCDUs, each with its own page and scratchpad
    Spec(name: "FMGC", page: "MCDU", index: 1, w: 1024, h: 512, fps: 8, screens: ["MCDU_L", "MCDU_R"]),
    Spec(name: "ND_L", page: "ND", index: 1, w: 768, h: 768, fps: 15),
    Spec(name: "ND_R", page: "ND", index: 2, w: 768, h: 768, fps: 8),
    Spec(name: "EFB", page: "EFB", index: 1, w: 1430, h: 1000, fps: 8),
    Spec(name: "ECAM_EWD", page: "EWD", index: 1, w: 768, h: 768, fps: 10),
    Spec(name: "ECAM_SD", page: "ECAM_SD", index: 1, w: 768, h: 768, fps: 8),
    // no picture: FlyByWire's flight warning system, ECAM control panel and system page logic run here
    Spec(name: "SYSTEMS", page: "SystemsHost", index: 1, w: 4, h: 4, fps: 0),
]

func argument(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return a[i + 1]
}

func log(_ text: String) { FileHandle.standardError.write((text + "\n").data(using: .utf8)!) }

/// Changes a WebKit setting that has no public name, only if this version of macOS still has it.
func allow(_ object: NSObject, _ key: String, _ value: Bool) {
    let setter = "_set" + key.prefix(1).uppercased() + key.dropFirst() + ":"
    if object.responds(to: NSSelectorFromString(setter)) {
        object.setValue(value, forKey: key)
    } else {
        log("WebKit setting \(key) not found; hidden displays may update slowly")
    }
}

/// Serves the display pages from their folder, so that nothing needs a web server.
final class Pages: NSObject, WKURLSchemeHandler {
    let root: URL
    init(root: URL) { self.root = root.standardizedFileURL }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let file = root.appendingPathComponent(String(url.path.dropFirst())).standardizedFileURL
        let types = ["html": "text/html", "js": "text/javascript", "css": "text/css", "svg": "image/svg+xml",
                     "png": "image/png", "jpg": "image/jpeg", "ttf": "font/ttf", "otf": "font/otf",
                     "woff": "font/woff", "woff2": "font/woff2", "json": "application/json"]
        let type = types[file.pathExtension.lowercased()] ?? "application/octet-stream"
        guard file.path.hasPrefix(root.path + "/"), let data = try? Data(contentsOf: file) else {
            let missing = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: [:])!
            task.didReceive(missing)
            task.didFinish()
            return
        }
        let ok = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
            "Content-Type": type + (type.hasPrefix("text/") ? "; charset=utf-8" : ""),
            "Content-Length": String(data.count), "Access-Control-Allow-Origin": "*"])!
        task.didReceive(ok)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

/// What the simulator shares between its views: events, stored settings, and the one web service (SimBrief).
final class Hub {
    var displays: [Display] = []
    private(set) var store: [String: String] = [:]
    private let file: URL
    private var dirty = false

    init(file: URL) {
        self.file = file
        if let data = try? Data(contentsOf: file), let saved = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
            store = saved
        }
        // the owner's SimBrief pilot ID, until another is typed into the EFB
        if store["A32NX_CONFIG_OVERRIDE_SIMBRIEF_USERID"] == nil { store["A32NX_CONFIG_OVERRIDE_SIMBRIEF_USERID"] = "579294" }
        dirty = true
    }

    var storeScript: String {
        let data = (try? JSONSerialization.data(withJSONObject: store)) ?? Data("{}".utf8)
        return "window.TRAINER_STORE = \(String(decoding: data, as: UTF8.self));"
    }

    func save() {
        guard dirty else { return }
        dirty = false
        if let data = try? JSONSerialization.data(withJSONObject: store, options: [.sortedKeys, .prettyPrinted]) {
            try? data.write(to: file, options: .atomic)
        }
    }

    func receive(_ text: String, from sender: Display) {
        guard let message = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let kind = message["k"] as? String else { return }
        let others = displays.filter { $0 !== sender }
        switch kind {
        case "listen":
            if let key = message["key"] as? String { sender.listening.insert(key) }
        case "data":
            let key = message["key"] as? String ?? ""
            for d in others where d.listening.contains(key) { d.queue(text) }
        case "trigger", "flow":
            others.forEach { $0.queue(text) }
        case "store":
            guard let key = message["key"] as? String else { return }
            store[key] = message["value"] as? String
            dirty = true
            others.forEach { $0.queue(text) }
        case "net":
            fetch(message, for: sender)
        default:
            break
        }
    }

    private func fetch(_ message: [String: Any], for sender: Display) {
        guard let id = message["id"] as? String, let address = message["url"] as? String,
              address.hasPrefix("https://www.simbrief.com/api/xml.fetcher.php?"), let url = URL(string: address) else { return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { data, response, error in
            let answer: [String: Any] = ["k": "net", "id": id, "status": (response as? HTTPURLResponse)?.statusCode ?? 0,
                "body": data.map { String(decoding: $0, as: UTF8.self) } ?? error?.localizedDescription ?? ""]
            DispatchQueue.main.async {
                if let reply = try? JSONSerialization.data(withJSONObject: answer) {
                    sender.queue(String(decoding: reply, as: UTF8.self))
                }
            }
        }.resume()
    }
}

final class Display: NSObject, WKScriptMessageHandler {
    var listening = Set<String>()
    private var mail: [String] = []
    weak var hub: Hub?
    let spec: Spec
    let window: NSWindow
    var web: WKWebView!
    let out: URL
    var socketFile: Int32 = -1
    var reader: DispatchSourceRead?
    var pending = ""
    var busy = false
    var sequence: [UInt32]
    var previous: [Data]
    var lastImage: CGImage?
    /// how closely the crew can be watching this screen, 0 (out of sight) to 1, told by the cockpit
    var attention = 1.0
    var lastChange = Date()
    /// after a touch the picture is taken faster for a moment, so that the glass answers the finger
    var boostUntil = Date.distantPast
    var due = Date.distantPast
    var started = Date.distantPast
    private var pointsWide: Double?

    /// Seconds between pictures: slower for a screen out of sight, and for one whose picture is standing still.
    var interval: Double {
        var rate = max(spec.fps * attention, 1.0)
        let now = Date()
        if now < boostUntil { rate = max(rate, spec.fps * 3) }
        else if now.timeIntervalSince(lastChange) > 1.5 { rate = min(rate, 4.0) }
        return 1.0 / rate
    }

    init(spec: Spec, pages: Pages, out: URL, port: UInt16, hub: Hub) {
        self.spec = spec
        self.out = out
        self.hub = hub
        sequence = Array(repeating: 0, count: spec.outputs.count)
        previous = Array(repeating: Data(), count: spec.outputs.count)
        let frame = NSRect(x: -30000, y: -30000, width: spec.w, height: spec.h)
        window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        super.init()

        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(pages, forURLScheme: "a320")
        config.preferences.inactiveSchedulingPolicy = .none
        // WebKit slows the timers of a page nobody can see to once a second; these pages feed the cockpit
        allow(config.preferences, "hiddenPageDOMTimerThrottlingEnabled", false)
        allow(config.preferences, "pageVisibilityBasedProcessSuppressionEnabled", false)
        config.suppressesIncrementalRendering = false
        let start = """
        window.INSTRUMENT_INDEX = \(spec.index);
        window.simHost = (t) => window.webkit.messageHandlers.sim.postMessage(t);
        window.busHost = (t) => window.webkit.messageHandlers.bus.postMessage(t);
        \(hub.storeScript)
        if (!crypto.randomUUID) crypto.randomUUID = () => Math.random().toString(16).slice(2) + Date.now().toString(16);
        addEventListener('error', (e) => window.webkit.messageHandlers.log.postMessage(String(e.message || e)));
        """
        config.userContentController.addUserScript(WKUserScript(source: start, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(self, name: "sim")
        config.userContentController.add(self, name: "log")
        config.userContentController.add(self, name: "bus")

        web = WKWebView(frame: NSRect(x: 0, y: 0, width: spec.w, height: spec.h), configuration: config)
        allow(web, "windowOcclusionDetectionEnabled", false)
        // one dot of the page to one dot of the cockpit screen: a Retina scale would draw four times as many
        if web.responds(to: NSSelectorFromString("_setOverrideDeviceScaleFactor:")) {
            web.setValue(1.0, forKey: "overrideDeviceScaleFactor")
        }
        window.contentView = web
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.orderBack(nil)
        connect(port: port)
        web.load(URLRequest(url: URL(string: "a320://site/\(spec.page).html?Index=\(spec.index)")!))
    }

    func connect(port: UInt16) {
        socketFile = socket(AF_INET, SOCK_DGRAM, 0)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        _ = withUnsafePointer(to: &address) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(socketFile, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        var size: Int32 = 1 << 20
        setsockopt(socketFile, SOL_SOCKET, SO_RCVBUF, &size, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(socketFile, F_SETFL, O_NONBLOCK)
        let source = DispatchSource.makeReadSource(fileDescriptor: socketFile, queue: .main)
        source.setEventHandler { [unowned self] in self.receive() }
        source.resume()
        reader = source
    }

    func receive() {
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let n = recv(socketFile, &buffer, buffer.count, 0)
            if n <= 0 { break }
            lastHeard = Date()
            pending += String(decoding: buffer[0..<n], as: UTF8.self)
        }
    }

    /// Sends text to the systems process, split on line ends to fit a local datagram.
    func send(_ text: String) {
        var packet = ""
        func flush() {
            if packet.isEmpty { return }
            _ = packet.withCString { Darwin.send(socketFile, $0, strlen($0), 0) }
            packet = ""
        }
        for line in text.split(separator: "\n") {
            if packet.utf8.count + line.utf8.count > 8000 { flush() }
            packet += line + "\n"
        }
        flush()
    }

    func queue(_ message: String) { mail.append(message) }

    func deliver() {
        if !mail.isEmpty {
            let batch = "[" + mail.joined(separator: ",") + "]"
            mail = []
            web.callAsyncJavaScript("window.SIM && SIM.bus(m)", arguments: ["m": batch], in: nil, in: .page, completionHandler: nil)
        }
        if pending.isEmpty { return }
        let text = pending
        pending = ""
        web.callAsyncJavaScript("window.SIM && SIM.apply(t)", arguments: ["t": text], in: nil, in: .page, completionHandler: nil)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String else { return }
        switch message.name {
        case "sim": send(text)
        case "bus": hub?.receive(text, from: self)
        default: log("\(spec.name): \(text)")
        }
    }

    func capture() {
        busy = true
        started = Date()
        let config = WKSnapshotConfiguration()
        config.rect = CGRect(x: 0, y: 0, width: spec.w, height: spec.h)
        if let pointsWide { config.snapshotWidth = NSNumber(value: pointsWide) }
        web.takeSnapshot(with: config) { [unowned self] image, error in
            self.busy = false
            guard let image, let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                if let error { log("\(self.spec.name): \(error.localizedDescription)") }
                return
            }
            // learn how many dots the system makes per point, then ask for exactly the size needed
            if self.pointsWide == nil {
                self.pointsWide = Double(self.spec.w) * Double(self.spec.w) / Double(max(picture.width, 1))
                if picture.width != self.spec.w { log("\(self.spec.name): first picture \(picture.width) wide") }
            }
            self.store(picture)
        }
    }

    /// File layout: "A32S", sequence, width, height (little endian), then RGBA rows.
    func store(_ picture: CGImage) {
        lastImage = picture
        let count = spec.outputs.count
        for (i, name) in spec.outputs.enumerated() {
            let part = count == 1 ? picture : picture.cropping(to: CGRect(x: picture.width * i / count, y: 0,
                                                                             width: picture.width / count, height: picture.height))
            if let part { publish(part, as: name, index: i) }
        }
    }

    private func publish(_ picture: CGImage, as name: String, index: Int) {
        let w = spec.w / spec.outputs.count, h = spec.h
        var pixels = Data(count: w * h * 4)
        pixels.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return }
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: w, height: h))
            context.interpolationQuality = .high
            context.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        if pixels == previous[index] { return }
        previous[index] = pixels
        lastChange = Date()
        sequence[index] &+= 1
        var file = Data("A32S".utf8)
        for value in [sequence[index], UInt32(w), UInt32(h)] {
            withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) }
        }
        file.append(pixels)
        let target = out.appendingPathComponent(name + ".rgba")
        let temporary = out.appendingPathComponent(name + ".tmp")
        do {
            try file.write(to: temporary)
            if rename(temporary.path, target.path) != 0 { log("\(name): could not publish the picture") }
        } catch { log("\(name): \(error.localizedDescription)") }
    }

    func png(to url: URL) {
        guard let lastImage else { return }
        let rep = NSBitmapImageRep(cgImage: lastImage)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

guard let site = argument("--site"), let outPath = argument("--out") else {
    log("usage: a320_screens --site <dir> --out <dir> [--port n] [--parent pid] [--dump seconds]")
    exit(2)
}
let port = UInt16(argument("--port") ?? "") ?? 47320
let parent = pid_t(argument("--parent") ?? "") ?? 0
let dump = Double(argument("--dump") ?? "")
let outFolder = URL(fileURLWithPath: outPath)
try? FileManager.default.createDirectory(at: outFolder, withIntermediateDirectories: true)

var lastHeard = Date()
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Cockpit displays")
let pages = Pages(root: URL(fileURLWithPath: site))
let hub = Hub(file: outFolder.deletingLastPathComponent().appendingPathComponent("settings.json"))
let skip = Set((argument("--skip") ?? "").split(separator: ",").map(String.init))
var paused = false
let displays = specs.filter { !skip.contains($0.name) }.map { Display(spec: $0, pages: pages, out: outFolder, port: port, hub: hub) }
hub.displays = displays

// touches and typing on the EFB arrive from the cockpit on the local port after the systems process's
let inputSocket = socket(AF_INET, SOCK_DGRAM, 0)
var inputAddress = sockaddr_in()
inputAddress.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
inputAddress.sin_family = sa_family_t(AF_INET)
inputAddress.sin_port = (port &+ 1).bigEndian
inputAddress.sin_addr.s_addr = inet_addr("127.0.0.1")
let bound = withUnsafePointer(to: &inputAddress) { p in
    p.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(inputSocket, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
}
if bound != 0 { log("EFB input port is in use; the EFB will not respond to the mouse") }
_ = fcntl(inputSocket, F_SETFL, O_NONBLOCK)
let inputSource = DispatchSource.makeReadSource(fileDescriptor: inputSocket, queue: .main)
inputSource.setEventHandler {
    var buffer = [UInt8](repeating: 0, count: 4096)
    while true {
        let n = recv(inputSocket, &buffer, buffer.count, 0)
        if n <= 0 { break }
        let text = String(decoding: buffer[0..<n], as: UTF8.self)
        let parsed = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        if let hold = parsed?["pause"] as? Bool {
            paused = hold
            continue
        }
        if let rates = parsed?["rates"] as? [String: Double] {
            for display in displays {
                let asked = display.spec.outputs.compactMap { rates[$0] }
                guard let most = asked.max() else { continue }
                if most > display.attention { display.due = .distantPast }
                display.attention = most
            }
            continue
        }
        guard let message = parsed,
              let view = message["view"] as? String, let display = displays.first(where: { $0.spec.name == view }) else { continue }
        display.lastChange = Date()
        display.web.callAsyncJavaScript("window.SIM && SIM.input(m)", arguments: ["m": message], in: nil, in: .page, completionHandler: nil)
        // the next picture comes straight after the page has handled the touch, and the pace stays high while the finger works
        let soon = Date().addingTimeInterval(0.04)
        display.boostUntil = Date().addingTimeInterval(1.5)
        if display.due > soon { display.due = soon }
    }
}
inputSource.resume()

var timers: [Timer] = []
func every(_ seconds: Double, _ work: @escaping () -> Void) {
    let timer = Timer(timeInterval: seconds, repeats: true) { _ in work() }
    RunLoop.main.add(timer, forMode: .common)
    timers.append(timer)
}
every(0.03) { displays.forEach { $0.deliver() } }
every(1.0) { hub.save() }
// a few pictures are taken at a time, the most overdue first, so that a busy moment slows the displays a little
// and never piles work up in front of the 3D cockpit
every(0.01) {
    if paused { return }
    let now = Date()
    // a picture that never arrives is given up on after two seconds
    var inFlight = displays.filter { $0.busy && now.timeIntervalSince($0.started) < 2 }.count
    for display in displays where display.busy && now.timeIntervalSince(display.started) >= 2 { display.busy = false }
    let waiting = displays.filter { $0.spec.fps > 0 && !$0.busy && $0.due <= now }
        .map { (display: $0, late: now.timeIntervalSince($0.due) / $0.interval) }
        .sorted { $0.late > $1.late }
    for item in waiting {
        if inFlight >= 2 { break }
        inFlight += 1
        item.display.due = now.addingTimeInterval(item.display.interval)
        item.display.capture()
    }
}
every(1.0) {
    displays.forEach { $0.send("ping") }
    if parent > 0 && kill(parent, 0) != 0 { exit(0) }
}
// after the systems process restarts, tell it again what each display listens to
every(3.0) {
    if Date().timeIntervalSince(lastHeard) > 2 {
        displays.forEach { $0.web.evaluateJavaScript("window.SIM && SIM.resubscribe()", completionHandler: nil) }
    }
}
if let dump {
    DispatchQueue.main.asyncAfter(deadline: .now() + dump) {
        for display in displays {
            display.png(to: outFolder.appendingPathComponent(display.spec.name + ".png"))
            display.web.evaluateJavaScript("JSON.stringify({subscribed: SIM.subscribed.size, errors: [...SIM.errors].slice(0, 5)})") { result, _ in
                log("\(display.spec.name) frames \(display.sequence) \(result as? String ?? "page not ready")")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { exit(0) }
    }
}
app.run()
