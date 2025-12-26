import SwiftUI

struct WaveVisualizerView: View {
    var isPlaying: Bool
    
    @State private var phase: Double = 0.0
    
    // Timer to drive animation
    let timer = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Layer 1
                AudioWaveShape(phase: phase, amplitude: isPlaying ? 10 : 0, frequency: 1.5)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 2)
                
                // Layer 2
                AudioWaveShape(phase: phase * 1.5 + 2, amplitude: isPlaying ? 15 : 0, frequency: 1.0)
                    .stroke(Color.primary.opacity(0.2), lineWidth: 2)
                
                // Layer 3 (Main)
                AudioWaveShape(phase: phase * 2 + 4, amplitude: isPlaying ? 8 : 0, frequency: 2.0)
                    .stroke(Color.primary.opacity(0.3), lineWidth: 2)
            }
            .opacity(isPlaying ? 1 : 0)
            .animation(.easeInOut(duration: 0.5), value: isPlaying)
        }
        .onReceive(timer) { _ in
            if isPlaying {
                withAnimation(.linear(duration: 0.05)) {
                    phase += 0.1
                }
            }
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
