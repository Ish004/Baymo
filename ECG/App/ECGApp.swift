//
//  ECGApp.swift
//  ECG
//
//  Created by Danil Masnaviev on 15.10.2026.
//

import SwiftUI

@main
struct ECGApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Large titles use the design's title teal (#00929C), like the onboarding headings.
        let teal = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0x54 / 255, green: 0xD9 / 255, blue: 0xDB / 255, alpha: 1)
                : UIColor(red: 0x00 / 255, green: 0x92 / 255, blue: 0x9C / 255, alpha: 1)
        }
        UINavigationBar.appearance().largeTitleTextAttributes = [.foregroundColor: teal]
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appDelegate.store)
        }
    }
}
