//
//  HiBarApp.swift
//  HiBar
//
//  Created by sean lee on 2025/12/22.
//

import SwiftUI

@main
struct HiBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
