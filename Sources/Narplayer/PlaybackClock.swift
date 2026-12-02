import SwiftUI

/// The fast-changing playback values. This small object keeps the time and the play state away
/// from the player model, so a time update does not re-render the playlist and the whole window.
@MainActor final class PlaybackClock:ObservableObject {
    @Published var time=0.0
    @Published var playing=false
}
