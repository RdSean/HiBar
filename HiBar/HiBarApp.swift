//
//  HiBarApp.swift
//  HiBar
//
//  Created by sean lee on 2025/12/22.
//

import Cocoa

@main
final class HiBarMain: NSObject {
    static func main() {
        autoreleasepool {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.setActivationPolicy(.accessory)
            app.run()
        }
    }
}
