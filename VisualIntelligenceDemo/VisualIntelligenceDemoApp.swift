//
//  VisualIntelligenceDemoApp.swift
//  VisualIntelligenceDemo
//
//  Created by Itsuki on 2026/06/09.
//

import AppIntents
import SwiftUI

@main
struct VisualIntelligenceDemoApp: App {
    private let manager: FoodsManager

    init() {
        let manager = FoodsManager()
        self.manager = manager
        AppDependencyManager.shared.add(dependency: manager)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(manager)
        }
    }
}
