import MixMeterUI
import SwiftUI

/// The app's entry point. Everything else lives in the MixMeterKit package,
/// so it can be compiled and tested on a Mac without Xcode.
@main
struct MixMeterApp: App {
    var body: some Scene {
        WindowGroup {
            MeterView()
        }
    }
}
