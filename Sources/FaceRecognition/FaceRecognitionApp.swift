import SwiftUI

@main
struct FaceRecognitionApp: App {
    var body: some Scene {
        WindowGroup("FaceRecognition") {
            ContentView()
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
