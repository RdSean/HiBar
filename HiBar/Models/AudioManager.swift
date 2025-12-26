import Foundation
import AVFoundation
import Combine

class AudioManager: ObservableObject {
    static let shared = AudioManager()
    
    private var player: AVAudioPlayer?
    
    @Published var isPlaying: Bool = false
    @Published var currentTrackName: String = ""
    
    private let soundFiles = [
        "campfire", "droplets", "howling-wind", "jungle", 
        "river", "walk-in-snow", "walk-on-gravel", 
        "walk-on-leaves", "waterfall", "waves", 
        "wind-in-trees", "wind"
    ]
    
    init() {
        setupAudioSession()
    }
    
    private func setupAudioSession() {
        // Ensure audio plays even in background if needed (though for a menu bar app, main bundle usually suffices)
        // For macOS, AVAudioSession is not used the same way as iOS, but we don't need special setup usually.
    }
    
    func togglePlay() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }
    
    func play() {
        if player == nil {
            playRandomTrack()
        } else {
            player?.play()
            isPlaying = true
        }
    }
    
    func pause() {
        player?.pause()
        isPlaying = false
    }
    
    func playRandomTrack() {
        guard let randomTrack = soundFiles.randomElement() else { return }
        playTrack(named: randomTrack)
    }
    
    func nextTrack() {
        playRandomTrack()
    }
    
    private func playTrack(named name: String) {
        guard let url = Bundle.main.url(forResource: name, withExtension: "mp3") else {
            print("Audio file not found: \(name)")
            return
        }
        
        do {
            player = try AVAudioPlayer(contentsOf: url)
            player?.numberOfLoops = -1 // Loop indefinitely
            player?.prepareToPlay()
            player?.play()
            
            currentTrackName = formatTrackName(name)
            isPlaying = true
        } catch {
            print("Failed to play audio: \(error)")
        }
    }
    
    private func formatTrackName(_ name: String) -> String {
        // Convert "walk-in-snow" to "Walk In Snow"
        return name.replacingOccurrences(of: "-", with: " ").capitalized
    }
}
