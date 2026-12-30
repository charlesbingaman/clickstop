import SwiftUI

/// Stands in for what the rest of Clickstop gives to Purchases.swift.
enum Storage { nonisolated(unsafe) static let defaults = UserDefaults.standard }
enum Sandbox { static let arguments: [String] = [] }

@main struct Host: App {
    var body: some Scene { WindowGroup { Text("Shop test") } }
}
