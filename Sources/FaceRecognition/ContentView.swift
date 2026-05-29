import AVFoundation
import SwiftUI

struct ContentView: View {
    /// One FaceStore per process — must be shared between the matching pipeline
    /// (which reads its in-memory cache) and the enrollment UI (which writes to it).
    /// A fresh `FaceStore()` per View-init would diverge those views of the JSON file.
    private static let sharedFaceStore: FaceStore? = {
        do { return try FaceStore() }
        catch {
            print("FaceStore initialization failed: \(error)")
            return nil
        }
    }()

    private static let sharedEmbeddingService = EmbeddingService()

    @StateObject private var cameraSession = CameraSession()
    @StateObject private var visionPipeline = VisionPipeline(
        faceStore: ContentView.sharedFaceStore,
        embeddingService: ContentView.sharedEmbeddingService
    )
    @State private var overlayLayer = FaceOverlayLayer()
    @State private var enrollmentPreviewLayer: AVCaptureVideoPreviewLayer?
    @State private var enrollmentOverlayLayer = FaceOverlayLayer()
    @State private var enrollmentController: EnrollmentController?
    @State private var showingEnrollment = false
    @State private var threshold: Float = UserDefaults.standard.float(forKey: "matchThreshold").nonZeroOrDefault(0.6)
    @State private var matchingEnabled: Bool = UserDefaults.standard.object(forKey: "matchingEnabled") as? Bool ?? true
    @State private var showingEnrolledList = false

    private var faceStore: FaceStore? { ContentView.sharedFaceStore }

    var body: some View {
        VStack(spacing: 0) {
            mainContent
            controlsBar
        }
        .frame(minWidth: 880, minHeight: 560)
        .task {
            visionPipeline.matchingEnabled = matchingEnabled
            visionPipeline.matchThreshold = threshold
            cameraSession.frameHandler = { [pipeline = visionPipeline] buffer, orientation in
                pipeline.process(pixelBuffer: buffer, orientation: orientation)
            }
            await cameraSession.start()
        }
        .onChange(of: threshold) { _, newValue in
            visionPipeline.matchThreshold = newValue
            UserDefaults.standard.set(newValue, forKey: "matchThreshold")
        }
        .onChange(of: matchingEnabled) { _, newValue in
            visionPipeline.matchingEnabled = newValue
            UserDefaults.standard.set(newValue, forKey: "matchingEnabled")
        }
        .onChange(of: visionPipeline.faces) { _, newFaces in
            overlayLayer.faces = newFaces
            enrollmentOverlayLayer.faces = newFaces
        }
        .sheet(isPresented: $showingEnrollment) {
            if let controller = enrollmentController, let previewLayer = enrollmentPreviewLayer {
                EnrollmentSheet(
                    controller: controller,
                    previewLayer: previewLayer,
                    overlayLayer: enrollmentOverlayLayer,
                    onDismiss: { showingEnrollment = false }
                )
            }
        }
        .sheet(isPresented: $showingEnrolledList) {
            EnrolledPeopleSheet(faceStore: faceStore) {
                showingEnrolledList = false
            }
        }
        .toolbar { toolbarContent }
    }

    @ViewBuilder
    private var mainContent: some View {
        if cameraSession.authState == .denied {
            permissionDeniedView
        } else if cameraSession.authState == .undetermined {
            ProgressView("Requesting camera permission…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            CameraPreviewView(previewLayer: cameraSession.primaryPreviewLayer,
                              overlayLayer: overlayLayer)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
        }
    }

    private var permissionDeniedView: some View {
        VStack(spacing: 12) {
            Image(systemName: "video.slash")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Camera access is required")
                .font(.title3)
            Text("Open System Settings → Privacy & Security → Camera and enable FaceRecognition.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 40)
            Button("Open System Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            cameraPicker
        }
        ToolbarItem(placement: .principal) {
            statusReadout
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                showingEnrolledList = true
            } label: {
                Label("Enrolled", systemImage: "person.2")
            }
            .help("View enrolled people")

            Button {
                presentEnrollment()
            } label: {
                Label("Enroll", systemImage: "person.crop.circle.badge.plus")
            }
            .disabled(cameraSession.authState != .authorized)
            .help("Capture samples to enroll a new face")
        }
    }

    private var cameraPicker: some View {
        Menu {
            ForEach(cameraSession.availableDevices, id: \.uniqueID) { device in
                Button {
                    cameraSession.switchDevice(to: device)
                } label: {
                    HStack {
                        Text(device.localizedName)
                        if device == cameraSession.currentDevice {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            if cameraSession.availableDevices.isEmpty {
                Text("No cameras found").foregroundStyle(.secondary)
            }
        } label: {
            Label(cameraSession.currentDevice?.localizedName ?? "Camera",
                  systemImage: "camera")
        }
        .menuStyle(.borderlessButton)
        .help("Choose camera")
    }

    private var statusReadout: some View {
        HStack(spacing: 16) {
            Label(String(format: "%.1f fps", visionPipeline.processedFPS),
                  systemImage: "speedometer")
                .labelStyle(.titleAndIcon)
                .font(.callout.monospacedDigit())
            Label("\(visionPipeline.faces.count) face\(visionPipeline.faces.count == 1 ? "" : "s")",
                  systemImage: "face.smiling")
                .labelStyle(.titleAndIcon)
                .font(.callout)
            if visionPipeline.matchingEnabled {
                Image(systemName: "person.fill.checkmark")
                    .foregroundStyle(.green)
                    .help("Recognition on")
            } else {
                Image(systemName: "person.fill.questionmark")
                    .foregroundStyle(.secondary)
                    .help("Recognition off")
            }
        }
    }

    private var controlsBar: some View {
        VStack(spacing: 6) {
            Divider()
            HStack(spacing: 14) {
                Toggle("Recognition", isOn: $matchingEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                HStack {
                    Text("Threshold").font(.callout)
                    Slider(value: $threshold, in: 0.2...1.5, step: 0.01)
                        .frame(maxWidth: 260)
                    Text(String(format: "%.2f", threshold))
                        .font(.callout.monospacedDigit())
                        .frame(width: 44, alignment: .trailing)
                }
                Spacer()
                if let error = cameraSession.lastError {
                    Text(error).font(.caption).foregroundStyle(.red).lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.background)
    }

    private func presentEnrollment() {
        let layer = cameraSession.makeAdditionalPreviewLayer()
        enrollmentPreviewLayer = layer
        enrollmentOverlayLayer = FaceOverlayLayer()
        enrollmentController = EnrollmentController(
            cameraSession: cameraSession,
            visionPipeline: visionPipeline,
            faceStore: faceStore
        )
        showingEnrollment = true
    }
}

struct EnrolledPeopleSheet: View {
    let faceStore: FaceStore?
    let onDismiss: () -> Void
    @State private var people: [FaceStore.Person] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Enrolled People").font(.title3).fontWeight(.semibold)
                Spacer()
                Button("Close") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            if people.isEmpty {
                VStack {
                    Spacer()
                    Text("No one enrolled yet.").foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                List {
                    ForEach(people) { person in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(person.name).font(.body)
                                Text("\(person.embeddings.count) sample\(person.embeddings.count == 1 ? "" : "s")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                try? faceStore?.remove(id: person.id)
                                reload()
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .listStyle(.inset)
            }
            if let path = faceStore?.storagePath {
                Text("Stored at: \(path)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
        .padding(20)
        .frame(minWidth: 420, minHeight: 320)
        .onAppear(perform: reload)
    }

    private func reload() {
        people = faceStore?.all() ?? []
    }
}

private extension Float {
    func nonZeroOrDefault(_ fallback: Float) -> Float {
        self == 0 ? fallback : self
    }
}
