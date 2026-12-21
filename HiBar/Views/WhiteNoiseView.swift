import SwiftUI

struct WaveVisualizerView: View {
    var isPlaying: Bool

    var body: some View {
        if isPlaying {
            // 仅在播放时驱动帧更新，暂停时完全零 CPU 开销
            TimelineView(.animation(minimumInterval: 0.05, paused: false)) { timeline in
                let phase = timeline.date.timeIntervalSinceReferenceDate * 2.0
                ZStack {
                    AudioWaveShape(phase: phase, amplitude: 10, frequency: 1.5)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 2)

                    AudioWaveShape(phase: phase * 1.5 + 2, amplitude: 15, frequency: 1.0)
                        .stroke(Color.primary.opacity(0.2), lineWidth: 2)

                    AudioWaveShape(phase: phase * 2 + 4, amplitude: 8, frequency: 2.0)
                        .stroke(Color.primary.opacity(0.3), lineWidth: 2)
                }
            }
            .transition(.opacity)
        } else {
            Color.clear
        }
    }
}

struct AudioWaveShape: Shape {
    var phase: Double
    var amplitude: CGFloat
    var frequency: Double
    
    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }
    
    func path(in rect: CGRect) -> Path {
        var path = Path()
        
        let width = Double(rect.width)
        let height = Double(rect.height)
        let midHeight = height / 2
        
        path.move(to: CGPoint(x: 0, y: midHeight))
        
        for x in stride(from: 0, through: width, by: 5) {
            let relativeX = x / width
            
            // Sine wave formula: y = A * sin(2π * f * x + phase)
            // Apply a window function (hanning/sine window) to taper ends so it looks like a contained wave
            // Window: sin(π * x) -> 0 at ends, 1 at center
            
            let window = sin(Double.pi * relativeX)
            let sine = sin(2 * Double.pi * frequency * relativeX + phase)
            
            let y = midHeight + (sine * amplitude * window)
            
            path.addLine(to: CGPoint(x: x, y: y))
        }
        
        return path
    }
}

struct WhiteNoiseView: View {
    @ObservedObject var audioManager: AudioManager
    
    var body: some View {
        ZStack {
            // Background Visualizer
            WaveVisualizerView(isPlaying: audioManager.isPlaying)
                .frame(height: 60)
                .clipped()
            
            // Content
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(audioManager.isPlaying ? audioManager.currentTrackName : "White Noise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.primary.opacity(0.8))
                    
                    Text(audioManager.isPlaying ? "Playing" : "Paused")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                Button(action: {
                    withAnimation(.easeInOut) {
                        audioManager.togglePlay()
                    }
                }) {
                    Image(systemName: audioManager.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16))
                        .foregroundColor(.primary.opacity(0.8))
                        .frame(width: 30, height: 30)
                        .background(Color.primary.opacity(0.05))
                        .clipShape(Circle())
                }
                .buttonStyle(PlainButtonStyle())
                
                Button(action: {
                    withAnimation {
                        audioManager.nextTrack()
                    }
                }) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(PlainButtonStyle())
                .padding(.leading, 4)
            }
            .padding(.horizontal, 16)
        }
        .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.secondary.opacity(0.1), lineWidth: 0.5)
        )
    }
}
