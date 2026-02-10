//
//  PulseApp.swift
//  Pulse
//
//  Created by zhuningli on 10/02/2026.
//

import SwiftUI

@main
struct PulseApp: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
        }
    }
}
