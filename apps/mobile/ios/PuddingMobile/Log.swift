import os

/// Unified logging. Read it in Console.app (pick the phone, filter on
/// subsystem `com.incompl.pudding.mobile`), or in Xcode's console.
enum Log {
    private static let subsystem = "com.incompl.pudding.mobile"
    static let stream = Logger(subsystem: subsystem, category: "stream")
    static let player = Logger(subsystem: subsystem, category: "player")
    static let siri = Logger(subsystem: subsystem, category: "siri")
}
