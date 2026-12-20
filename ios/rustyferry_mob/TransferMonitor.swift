import ActivityKit
import UIKit

@MainActor
@objc(RFTransferMonitor)
final class TransferMonitor: NSObject {
  private let refresh: () -> Void
  private var task = UIBackgroundTaskIdentifier.invalid
  private var timer: Timer?
  private var expired = false
  private var invalidated = false
  private var previous: [String: Double] = [:]
  private var sampledAt: TimeInterval = 0
  private var live: TransferDisplay?

  @objc(initWithRefresh:)
  init(refresh: @escaping () -> Void) {
    self.refresh = refresh
    super.init()
    if #available(iOS 16.1, *) { live = LiveTransfers() }
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(background), name: UIApplication.didEnterBackgroundNotification, object: nil)
    center.addObserver(self, selector: #selector(foreground), name: UIApplication.didBecomeActiveNotification, object: nil)
    center.addObserver(self, selector: #selector(invalidate), name: UIApplication.willTerminateNotification, object: nil)
  }

  @objc private func background() {
    guard !expired else { return }
    refresh()
    if !previous.isEmpty {
      guard task != .invalid else { expire(); return }
      startTimer()
    }
  }

  @objc private func foreground() {
    expired = false
    timer?.invalidate()
    timer = nil
    sampledAt = 0
    refresh()
  }

  private func startTimer() {
    guard timer == nil, task != .invalid else { return }
    timer = Timer.scheduledTimer(timeInterval: 1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
  }

  @objc private func tick() { refresh() }

  @objc(update:)
  func update(_ transfers: [String: [String: Any]]) {
    guard !invalidated, !expired else { return }
    let active = transfers.filter { $0.value["result"] == nil || $0.value["result"] is NSNull }
    guard !active.isEmpty else {
      if !previous.isEmpty { finish() }
      return
    }
    let app = UIApplication.shared
    if task == .invalid {
      task = app.beginBackgroundTask(withName: "RustyFerry transfers") { [weak self] in
        self?.expire()
      }
    }
    if app.applicationState == .background {
      guard task != .invalid else { expire(); return }
      startTimer()
    }

    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = now - sampledAt
    let bytes = active.mapValues { ($0["done"] as? NSNumber)?.doubleValue ?? 0 }
    let changed = bytes.keys != previous.keys
    guard changed || elapsed >= 1 || sampledAt == 0 else { return }
    var delta = 0.0
    for (id, value) in bytes {
      delta += max(0, value - (previous[id] ?? value))
    }
    let speed = sampledAt > 0 && elapsed > 0 ? delta / elapsed : 0
    previous = bytes
    sampledAt = now
    let totals = active.values.map { ($0["total"] as? NSNumber)?.doubleValue ?? 0 }
    live?.show(count: active.count, incoming: active.values.filter { $0["incoming"] as? Bool == true }.count,
               done: bytes.values.reduce(0, +), total: totals.contains(0) ? 0 : totals.reduce(0, +), speed: speed)
  }

  private func expire() {
    // Late worker replies must not renew an expired assertion before foregrounding.
    expired = true
    finish()
  }

  @objc func invalidate() {
    invalidated = true
    NotificationCenter.default.removeObserver(self)
    finish()
  }

  private func finish() {
    timer?.invalidate()
    timer = nil
    previous.removeAll()
    sampledAt = 0
    if let ending = live?.end(), !expired, !invalidated {
      let current = task
      Task {
        await ending.value
        if task == current && previous.isEmpty { releaseTask() }
      }
    } else {
      releaseTask()
    }
  }

  private func releaseTask() {
    if task != .invalid {
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
    }
  }
}

@MainActor
private protocol TransferDisplay {
  func show(count: Int, incoming: Int, done: Double, total: Double, speed: Double)
  func end() -> Task<Void, Never>?
}

@available(iOS 16.1, *)
@MainActor
private final class LiveTransfers: TransferDisplay {
  private typealias FerryActivity = Activity<TransferAttributes>
  private var activity: FerryActivity?
  private var attempted = false

  init() {
    // A previous process may have been killed without a termination callback.
    for orphan in FerryActivity.activities {
      Task { await orphan.end(using: nil, dismissalPolicy: .immediate) }
    }
  }

  func show(count: Int, incoming: Int, done: Double, total: Double, speed: Double) {
    let state = TransferAttributes.ContentState(count: count, incoming: incoming, done: done,
                                                total: total, bytesPerSecond: speed)
    if let activity {
      Task {
        if #available(iOS 16.2, *) {
          await activity.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(15)))
        } else {
          await activity.update(using: state)
        }
      }
      return
    }
    guard !attempted, UIApplication.shared.applicationState == .active,
          ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    attempted = true
    do {
      if #available(iOS 16.2, *) {
        activity = try FerryActivity.request(attributes: TransferAttributes(),
          content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(15)), pushType: nil)
      } else {
        activity = try FerryActivity.request(attributes: TransferAttributes(), contentState: state, pushType: nil)
      }
    } catch {
      NSLog("RustyFerry Live Activity unavailable: %@", error.localizedDescription)
    }
  }

  func end() -> Task<Void, Never>? {
    attempted = false
    guard let activity else { return nil }
    self.activity = nil
    return Task { await activity.end(using: nil, dismissalPolicy: .immediate) }
  }
}
