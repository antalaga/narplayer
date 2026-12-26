import AppKit
import MediaPlayer

/// Media keys, AirPods and Control Center. They control the player that played last.
/// Nothing is set up until a video or song plays, so looking at photos leaves the media keys to other apps.
@MainActor final class NowPlaying {
    static let shared=NowPlaying()
    private(set) weak var owner:PlayerModel?
    private var ready=false

    func update(_ model:PlayerModel) {
        if model.clock.playing { owner=model;connect() }
        guard owner === model else { return }
        let center=MPNowPlayingInfoCenter.default()
        guard model.player != nil,let kind=model.item?.kind,kind != .photo else {
            center.nowPlayingInfo=nil;center.playbackState = .stopped;return
        }
        var info:[String:Any]=[
            MPMediaItemPropertyTitle:model.title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime:model.clock.time,
            MPNowPlayingInfoPropertyPlaybackRate:model.clock.playing ? 1.0:0.0,
            MPNowPlayingInfoPropertyMediaType:(kind == .video ? MPNowPlayingInfoMediaType.video:.audio).rawValue
        ]
        if model.duration>0 { info[MPMediaItemPropertyPlaybackDuration]=model.duration }
        if !model.artist.isEmpty { info[MPMediaItemPropertyArtist]=model.artist }
        if let art=model.artwork,art.size.width>0 { info[MPMediaItemPropertyArtwork]=Self.artwork(art) }
        center.nowPlayingInfo=info
        center.playbackState=model.clock.playing ? .playing:.paused
    }
    func release(_ model:PlayerModel) {
        guard owner === model else { return }
        owner=nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo=nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
    /// The system asks for the cover on a thread of its own.
    private nonisolated static func artwork(_ image:NSImage)->MPMediaItemArtwork { MPMediaItemArtwork(boundsSize:image.size) { _ in image } }

    private func connect() {
        guard !ready else { return }
        ready=true
        let commands=MPRemoteCommandCenter.shared()
        func on(_ command:MPRemoteCommand,_ action:@escaping @MainActor (PlayerModel)->Void) {
            command.addTarget { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { if let model=NowPlaying.shared.owner { action(model) } } }
                return .success
            }
        }
        on(commands.togglePlayPauseCommand) { $0.togglePlay() }
        on(commands.playCommand) { if !$0.clock.playing { $0.togglePlay() } }
        on(commands.pauseCommand) { if $0.clock.playing { $0.togglePlay() } }
        on(commands.nextTrackCommand) { $0.next() }
        on(commands.previousTrackCommand) { $0.previous() }
        commands.changePlaybackPositionCommand.addTarget { event in
            guard let time=(event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            DispatchQueue.main.async { MainActor.assumeIsolated { NowPlaying.shared.owner?.seek(time) } }
            return .success
        }
    }
}
