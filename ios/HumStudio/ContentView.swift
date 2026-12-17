import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "waveform")
                    .font(.system(size: 48))
                    .foregroundStyle(.tint)
                Text("허밍을 녹음하고 어울리는 코드 후보를 찾는 앱을 준비하고 있어요.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("허밍 코드 스튜디오")
        }
    }
}

#Preview {
    ContentView()
}
