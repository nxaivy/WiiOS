import Foundation

enum CoreRuntime {
    enum State {
        case sourceLinked
        case unavailable
    }

    static var state: State {
        // Cemu is currently included as a source submodule only.
        // Replace this with the native C++ bridge once the iOS port builds.
        .sourceLinked
    }

    static var title: String {
        switch state {
        case .sourceLinked:
            return "Cemu core not initialized"
        case .unavailable:
            return "Cemu core unavailable"
        }
    }

    static var detail: String {
        "The Cemu source is present, but its iOS platform layer and Metal renderer still need to be ported."
    }
}
