import Flutter
import GameController
import UIKit

final class OsmiumRemoteInput: NSObject {
  private let events: OsmiumEventStream
  private let controller: () -> OsmiumViewController?
  private var gamepadTimer: Timer?
  private var slots: [Int: GCController] = [:]
  private var states: [Int: [String: Int]] = [:]
  private var mouse: GCMouseInput?
  private var mouseButtons: [(GCControllerButtonInput, Int)] = []
  private var pressedButtons: Set<Int> = []
  private var captureRequest = 0

  init(events: OsmiumEventStream, controller: @escaping () -> OsmiumViewController?) {
    self.events = events
    self.controller = controller
    super.init()
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(lostFocus),
                       name: UIScene.willDeactivateNotification, object: nil)
    center.addObserver(self, selector: #selector(syncPointerLock),
                       name: UIPointerLockState.didChangeNotification, object: nil)
  }

  func setListening(_ listening: Bool) {
    gamepadTimer?.invalidate()
    gamepadTimer = nil
    if listening {
      let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.poll() }
      RunLoop.main.add(timer, forMode: .common)
      gamepadTimer = timer
    } else {
      lostFocus()
    }
  }

  @objc private func lostFocus() {
    setPointerCapture(false) { _ in }
    for index in slots.keys { disconnectPad(index) }
    slots.removeAll()
    states.removeAll()
  }

  func setPointerCapture(_ enabled: Bool, result: @escaping FlutterResult) {
    captureRequest += 1
    let request = captureRequest
    guard enabled, let view = controller(), GCMouse.current?.mouseInput != nil else {
      controller()?.wantsPointerLock = false
      clearMouse()
      result(false)
      return
    }
    view.wantsPointerLock = true
    // UIKit grants pointer lock asynchronously and can decline in a windowed layout.
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(180)) { [weak self, weak view] in
      guard let self, self.captureRequest == request else { result(false); return }
      self.syncPointerLock()
      if self.mouse == nil { view?.wantsPointerLock = false }
      result(self.mouse != nil)
    }
  }

  @objc private func syncPointerLock() {
    guard let view = controller(), view.wantsPointerLock,
          let scene = view.view.window?.windowScene, scene.activationState == .foregroundActive,
          scene.pointerLockState?.isLocked == true,
          let device = GCMouse.current, let input = device.mouseInput else {
      if mouse != nil { controller()?.wantsPointerLock = false }
      clearMouse()
      return
    }
    if mouse === input { return }
    clearMouse()
    mouse = input
    device.handlerQueue = .main
    input.mouseMovedHandler = { [weak self] _, dx, dy in
      self?.events.sink?(["kind": "pointer_delta", "dx": Double(dx), "dy": -Double(dy)])
    }
    input.scroll.valueChangedHandler = { [weak self] _, x, y in
      let dx = Int((x * 120).rounded())
      let dy = Int((y * 120).rounded())
      if dx != 0 || dy != 0 {
        self?.events.sink?(["kind": "pointer_wheel", "dx": dx, "dy": dy])
      }
    }
    let buttons: [(GCControllerButtonInput?, Int)] = [
      (input.leftButton, 1), (input.middleButton, 2), (input.rightButton, 3),
    ]
    mouseButtons = buttons.compactMap { button, code in button.map { ($0, code) } }
    for (button, code) in mouseButtons {
      button.pressedChangedHandler = { [weak self] _, _, down in self?.sendButton(code, down) }
      if button.isPressed { sendButton(code, true) }
    }
    events.sink?(["kind": "pointer_capture", "active": true])
  }

  private func sendButton(_ code: Int, _ down: Bool) {
    if down { pressedButtons.insert(code) } else { pressedButtons.remove(code) }
    events.sink?(["kind": "pointer_button", "button": code, "isDown": down])
  }

  private func clearMouse() {
    guard let mouse else { return }
    mouse.mouseMovedHandler = nil
    mouse.scroll.valueChangedHandler = nil
    for (button, _) in mouseButtons { button.pressedChangedHandler = nil }
    for code in Array(pressedButtons) { sendButton(code, false) }
    mouseButtons.removeAll()
    self.mouse = nil
    events.sink?(["kind": "pointer_capture", "active": false])
  }

  private func disconnectPad(_ index: Int) {
    events.sink?(["kind": "gamepad", "controllerIndex": index, "connected": 0])
  }

  private func poll() {
    syncPointerLock()
    guard controller()?.view.window?.windowScene?.activationState == .foregroundActive else { return }
    let devices = GCController.controllers().filter { $0.extendedGamepad != nil }
    for index in Array(slots.keys) {
      if let device = slots[index], !devices.contains(where: { $0 === device }) {
        disconnectPad(index)
        slots.removeValue(forKey: index)
        states.removeValue(forKey: index)
      }
    }
    for device in devices where !slots.values.contains(where: { $0 === device }) {
      guard let index = (0..<4).first(where: { slots[$0] == nil }) else { break }
      slots[index] = device
    }
    for (index, device) in slots {
      guard let pad = device.extendedGamepad else { continue }
      let buttons: [(GCControllerButtonInput?, Int)] = [
        (pad.dpad.up, 1), (pad.dpad.down, 2), (pad.dpad.left, 4), (pad.dpad.right, 8),
        (pad.buttonMenu, 0x10), (pad.buttonOptions, 0x20), (pad.leftThumbstickButton, 0x40),
        (pad.rightThumbstickButton, 0x80), (pad.leftShoulder, 0x100), (pad.rightShoulder, 0x200),
        (pad.buttonHome, 0x400), (pad.buttonA, 0x1000), (pad.buttonB, 0x2000),
        (pad.buttonX, 0x4000), (pad.buttonY, 0x8000),
      ]
      let mask = buttons.reduce(0) { $0 | ($1.0?.isPressed == true ? $1.1 : 0) }
      let state = [
        "controllerIndex": index, "connected": 1, "buttonsMask": mask,
        "leftTrigger": Int(pad.leftTrigger.value * 255), "rightTrigger": Int(pad.rightTrigger.value * 255),
        "leftThumbX": Int(pad.leftThumbstick.xAxis.value * 32767),
        "leftThumbY": Int(pad.leftThumbstick.yAxis.value * 32767),
        "rightThumbX": Int(pad.rightThumbstick.xAxis.value * 32767),
        "rightThumbY": Int(pad.rightThumbstick.yAxis.value * 32767),
      ]
      if states[index] != state {
        states[index] = state
        var event: [String: Any] = state
        event["kind"] = "gamepad"
        events.sink?(event)
      }
    }
  }

  deinit { gamepadTimer?.invalidate() }
}
