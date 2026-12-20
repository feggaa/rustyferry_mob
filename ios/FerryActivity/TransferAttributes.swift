import ActivityKit

@available(iOS 16.1, *)
struct TransferAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    let count: Int
    let incoming: Int
    let done: Double
    let total: Double
    let bytesPerSecond: Double
  }
}
