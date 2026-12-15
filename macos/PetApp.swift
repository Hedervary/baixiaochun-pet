import AppKit
import WebKit
import CoreGraphics

private final class Assets: NSObject, WKURLSchemeHandler {
    private let root = Bundle.main.resourceURL!

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.host == "app" else {
            task.didFailWithError(URLError(.badURL)); return
        }
        let path = url.path == "/" ? "/web/index.html" : url.path
        let file = root.appendingPathComponent(String(path.dropFirst())).standardizedFileURL
        guard file.path.hasPrefix(root.path + "/"),
              let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        let mime: String
        switch file.pathExtension.lowercased() {
        case "html": mime = "text/html"
        case "js": mime = "text/javascript"
        case "css": mime = "text/css"
        case "json": mime = "application/json"
        case "png": mime = "image/png"
        case "mp3": mime = "audio/mpeg"
        default: mime = "application/octet-stream"
        }
        task.didReceive(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                        headerFields: ["Content-Type": mime, "Content-Length": String(data.count)])!)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

private final class PetApp: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    private var window: NSWindow!
    private var web: WKWebView!
    private var status: NSStatusItem!
    private var menu: NSMenu!
    private var ready = false
    private var dragStart: (pointer: NSPoint, origin: NSPoint)?
    private var cursorBusy = false
    private var lastMenuAt = Date.distantPast
    private var globalMonitors: [Any] = []
    private var keyboardTap: CFMachPort?
    private var keyboardSource: CFRunLoopSource?
    private var keyboardPermissionItem: NSMenuItem?
    private var cursorTimer: Timer?
    private var permissionTimer: Timer?
    private let defaults = UserDefaults.standard

    func applicationDidFinishLaunching(_ notification: Notification) {
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "local.baixiaochun.pet.mac")
            .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "白小纯桌宠已经在运行"
            alert.informativeText = "请先从菜单栏退出旧实例，再启动新版本。"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.accessory)
        if let icon = NSImage(contentsOf: Bundle.main.resourceURL!.appendingPathComponent("icon.png")) {
            NSApp.applicationIconImage = icon
        }
        let size = NSSize(width: 420, height: 250)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let savedX = defaults.object(forKey: "x") as? Double
        let savedY = defaults.object(forKey: "y") as? Double
        let origin = NSPoint(x: min(max(savedX ?? screen.maxX - size.width - 30, screen.minX), screen.maxX - size.width),
                             y: min(max(savedY ?? screen.minY + 30, screen.minY), screen.maxY - size.height))
        window = NSWindow(contentRect: NSRect(origin: origin, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.level = (defaults.object(forKey: "topMost") as? Bool ?? true) ? .floating : .normal
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = false

        let controller = WKUserContentController()
        controller.add(self, name: "pet")
        controller.addUserScript(WKUserScript(source: """
            window.petHost = {
              postMessage: message => window.webkit.messageHandlers.pet.postMessage(message),
              addEventListener: (name, handler) => window.addEventListener('petHostMessage', handler)
            };
            window.addEventListener('error', event => window.webkit.messageHandlers.pet.postMessage({type:'error', message:event.message}));
            window.addEventListener('unhandledrejection', event => window.webkit.messageHandlers.pet.postMessage({type:'error', message:String(event.reason)}));
            const originalConsoleError = console.error.bind(console);
            console.error = (...args) => { window.webkit.messageHandlers.pet.postMessage({type:'error', message:args.map(String).join(' ')}); originalConsoleError(...args); };
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.mediaTypesRequiringUserActionForPlayback = []
        config.setURLSchemeHandler(Assets(), forURLScheme: "pet")
        web = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
        web.underPageBackgroundColor = .clear
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = self
        window.contentView = web
        window.orderFront(nil)
        web.load(URLRequest(url: URL(string: "pet://app/web/index.html")!))

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.title = "白小纯"
        status.button?.image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "白小纯桌宠")
        status.button?.imagePosition = .imageLeading
        buildMenu()
        installMonitors()
        updateKeyboardMonitoring(requestAccess: true)
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.updateKeyboardMonitoring(requestAccess: false)
        }
        cursorTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in self?.updateCursor() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        cursorTimer?.invalidate()
        permissionTimer?.invalidate()
        for monitor in globalMonitors { NSEvent.removeMonitor(monitor) }
        if let keyboardSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), keyboardSource, .commonModes) }
        if let keyboardTap { CFMachPortInvalidate(keyboardTap) }
    }

    private func buildMenu() {
        menu = NSMenu()
        addItem("显示 / 隐藏", #selector(toggleVisible))
        addItem("始终置顶", #selector(toggleTopMost), state: defaults.object(forKey: "topMost") as? Bool ?? true)
        addItem("点击穿透", #selector(togglePassThrough), state: defaults.bool(forKey: "passThrough"))
        menu.addItem(.separator())
        addItem("键鼠联动", #selector(toggleInput), state: defaults.object(forKey: "inputLink") as? Bool ?? true)
        let permission = NSMenuItem(title: "键盘监听：检查中", action: #selector(requestKeyboardPermission), keyEquivalent: "")
        permission.target = self
        menu.addItem(permission)
        keyboardPermissionItem = permission
        addItem("悬停语音", #selector(toggleVoice), state: defaults.object(forKey: "voiceLoop") as? Bool ?? true)
        addItem("静音", #selector(toggleMute), state: defaults.bool(forKey: "muted"))
        addItem("摸鱼模式", #selector(toggleFishing), state: defaults.bool(forKey: "fishing"))
        menu.addItem(.separator())
        addItem("重载皮肤", #selector(reload))
        addItem("退出", #selector(quit))
        status.menu = menu
        window.ignoresMouseEvents = defaults.bool(forKey: "passThrough")
    }

    private func addItem(_ title: String, _ action: Selector, state: Bool = false) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = state ? .on : .off
        menu.addItem(item)
    }

    private func toggle(_ title: String, key: String, message: String) {
        guard let item = menu.items.first(where: { $0.title == title }) else { return }
        let on = item.state != .on
        item.state = on ? .on : .off
        defaults.set(on, forKey: key)
        send(["type": message, "on": on])
    }

    @objc private func toggleVisible() {
        if window.isVisible { window.orderOut(nil); send(["type": "visible", "on": false]) }
        else { window.orderFrontRegardless(); send(["type": "visible", "on": true]) }
    }
    @objc private func toggleTopMost() {
        toggle("始终置顶", key: "topMost", message: "topMost")
        window.level = defaults.bool(forKey: "topMost") ? .floating : .normal
    }
    @objc private func togglePassThrough() {
        toggle("点击穿透", key: "passThrough", message: "passthrough")
        window.ignoresMouseEvents = defaults.bool(forKey: "passThrough")
    }
    @objc private func toggleInput() {
        toggle("键鼠联动", key: "inputLink", message: "inputLink")
        updateKeyboardMonitoring(requestAccess: true)
    }
    @objc private func requestKeyboardPermission() {
        updateKeyboardMonitoring(requestAccess: true)
        if !CGPreflightListenEventAccess(),
           let settings = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ListenEvent") {
            NSWorkspace.shared.open(settings)
        }
    }
    @objc private func toggleVoice() { toggle("悬停语音", key: "voiceLoop", message: "voiceLoop") }
    @objc private func toggleMute() { toggle("静音", key: "muted", message: "mute") }
    @objc private func toggleFishing() { toggle("摸鱼模式", key: "fishing", message: "fishing") }
    @objc private func reload() { send(["type": "reload"]) }
    @objc private func quit() { NSApp.terminate(nil) }

    private func send(_ message: [String: Any]) {
        guard ready, let data = try? JSONSerialization.data(withJSONObject: message),
              let json = String(data: data, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.dispatchEvent(new MessageEvent('petHostMessage', {data: \(json)}))")
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "ready":
            ready = true
            NSLog("白小纯页面已就绪")
            send(["type": "init", "skinId": "baixiaochun", "outfitId": "daily",
                  "inputLink": defaults.object(forKey: "inputLink") as? Bool ?? true,
                  "voiceLoop": defaults.object(forKey: "voiceLoop") as? Bool ?? true,
                  "fishing": defaults.bool(forKey: "fishing")])
            send(["type": "mute", "on": defaults.bool(forKey: "muted")])
            if !CGPreflightListenEventAccess(), defaults.object(forKey: "inputLink") as? Bool ?? true {
                send(["type": "keyboardPermission"])
            }
        case "dragStart": dragStart = (NSEvent.mouseLocation, window.frame.origin)
        case "dragMove":
            if let start = dragStart {
                let now = NSEvent.mouseLocation
                window.setFrameOrigin(NSPoint(x: start.origin.x + now.x - start.pointer.x,
                                              y: start.origin.y + now.y - start.pointer.y))
            }
        case "dragEnd":
            dragStart = nil
            defaults.set(window.frame.origin.x, forKey: "x")
            defaults.set(window.frame.origin.y, forKey: "y")
        case "menu":
            if Date().timeIntervalSince(lastMenuAt) > 0.3 {
                lastMenuAt = Date()
                menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            }
        case "error": NSLog("白小纯网页错误: %@", body["message"] as? String ?? "unknown")
        default: break
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        NSLog("白小纯页面加载失败: %@", error.localizedDescription)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        NSLog("白小纯页面加载失败: %@", error.localizedDescription)
    }

    private func installMonitors() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp,
            .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .scrollWheel]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in self?.forward(event) }) {
            globalMonitors.append(monitor)
        }
    }

    private func updateKeyboardMonitoring(requestAccess: Bool) {
        guard defaults.object(forKey: "inputLink") as? Bool ?? true else {
            keyboardPermissionItem?.title = "键盘联动：已关闭"
            keyboardPermissionItem?.isEnabled = false
            return
        }
        if keyboardTap != nil {
            keyboardPermissionItem?.title = "键盘监听：已启用"
            keyboardPermissionItem?.isEnabled = false
            return
        }
        if !CGPreflightListenEventAccess(), requestAccess { _ = CGRequestListenEventAccess() }
        guard CGPreflightListenEventAccess() else {
            keyboardPermissionItem?.title = "键盘权限：未授权（点击申请）"
            keyboardPermissionItem?.isEnabled = true
            return
        }
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) |
                   (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .listenOnly, eventsOfInterest: mask,
                                          callback: { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<PetApp>.fromOpaque(userInfo).takeUnretainedValue()
            if type == .tapDisabledByTimeout {
                DispatchQueue.main.async {
                    if let tap = owner.keyboardTap { CGEvent.tapEnable(tap: tap, enable: true) }
                }
                return Unmanaged.passUnretained(event)
            }
            guard type == .keyDown || type == .keyUp else { return Unmanaged.passUnretained(event) }
            let key = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            DispatchQueue.main.async { owner.forwardKeyboard(type, key: key) }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            keyboardPermissionItem?.title = "键盘监听：启动失败（点击重试）"
            keyboardPermissionItem?.isEnabled = true
            return
        }
        keyboardTap = tap
        keyboardSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        keyboardPermissionItem?.title = "键盘监听：已启用"
        keyboardPermissionItem?.isEnabled = false
    }

    private func forwardKeyboard(_ type: CGEventType, key: UInt16) {
        guard ready, window.isVisible, defaults.object(forKey: "inputLink") as? Bool ?? true else { return }
        let evt = type == .keyDown ? "keydown" : "keyup"
        send(["type": "input", "evt": evt, "code": keyCode(key)])
    }

    private func forward(_ event: NSEvent) {
        guard ready, window.isVisible, defaults.object(forKey: "inputLink") as? Bool ?? true else { return }
        let evt: String
        let code: String
        switch event.type {
        case .leftMouseDown: evt = "mousedown"; code = "MouseLeft"
        case .leftMouseUp: evt = "mouseup"; code = "MouseLeft"
        case .rightMouseDown: evt = "mousedown"; code = "MouseRight"
        case .rightMouseUp: evt = "mouseup"; code = "MouseRight"
        case .otherMouseDown: evt = "mousedown"; code = "MouseMiddle"
        case .otherMouseUp: evt = "mouseup"; code = "MouseMiddle"
        case .scrollWheel: evt = "wheel"; code = event.scrollingDeltaY > 0 ? "WheelUp" : "WheelDown"
        default: return
        }
        send(["type": "input", "evt": evt, "code": code])
    }

    private func keyCode(_ key: UInt16) -> String {
        let letters: [UInt16: String] = [0:"KeyA",1:"KeyS",2:"KeyD",3:"KeyF",4:"KeyH",5:"KeyG",6:"KeyZ",7:"KeyX",8:"KeyC",9:"KeyV",11:"KeyB",12:"KeyQ",13:"KeyW",14:"KeyE",15:"KeyR",16:"KeyY",17:"KeyT",31:"KeyO",32:"KeyU",34:"KeyI",35:"KeyP",37:"KeyL",38:"KeyJ",40:"KeyK",45:"KeyN",46:"KeyM"]
        let others: [UInt16: String] = [18:"Digit1",19:"Digit2",20:"Digit3",21:"Digit4",22:"Digit6",23:"Digit5",25:"Digit9",26:"Digit7",28:"Digit8",29:"Digit0",36:"Enter",48:"Tab",49:"Space",51:"Backspace",53:"Escape",54:"MetaRight",55:"MetaLeft",56:"ShiftLeft",57:"CapsLock",58:"AltLeft",59:"ControlLeft",60:"ShiftRight",61:"AltRight",62:"ControlRight",123:"ArrowLeft",124:"ArrowRight",125:"ArrowDown",126:"ArrowUp"]
        return letters[key] ?? others[key] ?? "KeyOther"
    }

    private func updateCursor() {
        guard ready, window.isVisible else { return }
        let point = NSEvent.mouseLocation
        let frame = window.frame
        let local = NSPoint(x: point.x - frame.minX, y: frame.maxY - point.y)
        let inside = local.x >= 0 && local.y >= 0 && local.x < frame.width && local.y < frame.height
        let screen = NSScreen.screens.first(where: { $0.frame.contains(point) })?.frame ?? NSScreen.main?.frame ?? frame
        send(["type": "input", "evt": "mousemove",
              "nx": (point.x - screen.minX) / max(1, screen.width),
              "ny": (screen.maxY - point.y) / max(1, screen.height)])
        send(["type": "cursor", "on": inside, "nx": local.x / frame.width, "ny": local.y / frame.height])
        guard inside, !defaults.bool(forKey: "passThrough"), !cursorBusy, dragStart == nil else {
            if !inside && !defaults.bool(forKey: "passThrough") { window.ignoresMouseEvents = true }
            return
        }
        cursorBusy = true
        web.evaluateJavaScript("Boolean(window.__pet?.hitTest(\(local.x), \(local.y)))") { [weak self] result, _ in
            guard let self else { return }
            self.cursorBusy = false
            self.window.ignoresMouseEvents = !(result as? Bool ?? false)
        }
    }
}

let app = NSApplication.shared
private let delegate = PetApp()
app.delegate = delegate
app.run()
