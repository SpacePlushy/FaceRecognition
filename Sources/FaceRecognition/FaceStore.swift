import Foundation

final class FaceStore {
    struct Person: Codable, Identifiable, Equatable {
        let id: UUID
        var name: String
        var embeddings: [[Float]]
    }

    struct Match: Equatable {
        let name: String
        let distance: Float
    }

    private let storeURL: URL
    private let queue = DispatchQueue(label: "io.palmisano.FaceRecognition.facestore")
    private var people: [Person] = []

    /// Designated initializer: enroll/match against a `faces.json` file inside
    /// `directory`. Used directly by tests with a temp directory; the no-arg
    /// `convenience init()` below resolves the production location.
    init(directory: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        self.storeURL = directory.appendingPathComponent("faces.json")
        try load()
    }

    /// Production initializer: stores at
    /// `<Application Support>/FaceRecognition/faces.json` (sandboxed under the
    /// app's container when the app runs sandboxed).
    convenience init() throws {
        let fm = FileManager.default
        let appSupport = try fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = appSupport.appendingPathComponent("FaceRecognition", isDirectory: true)
        try self.init(directory: dir)
    }

    var storagePath: String { storeURL.path }

    func enroll(name: String, embeddings: [[Float]]) throws {
        try queue.sync {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if let idx = people.firstIndex(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                people[idx].embeddings.append(contentsOf: embeddings)
            } else {
                people.append(Person(id: UUID(), name: trimmed, embeddings: embeddings))
            }
            try save()
        }
    }

    func remove(id: UUID) throws {
        try queue.sync {
            people.removeAll { $0.id == id }
            try save()
        }
    }

    func removeAll() throws {
        try queue.sync {
            people.removeAll()
            try save()
        }
    }

    func all() -> [Person] {
        queue.sync { people }
    }

    func match(embedding: [Float], threshold: Float) -> Match? {
        queue.sync {
            var best: Match?
            for person in people {
                for stored in person.embeddings {
                    let d = Self.euclideanDistance(embedding, stored)
                    if d < (best?.distance ?? .greatestFiniteMagnitude) {
                        best = Match(name: person.name, distance: d)
                    }
                }
            }
            guard let candidate = best, candidate.distance <= threshold else { return nil }
            return candidate
        }
    }

    private func load() throws {
        guard FileManager.default.fileExists(atPath: storeURL.path) else {
            people = []
            return
        }
        let data = try Data(contentsOf: storeURL)
        people = try JSONDecoder().decode([Person].self, from: data)
    }

    private func save() throws {
        let data = try JSONEncoder().encode(people)
        try data.write(to: storeURL, options: [.atomic])
    }

    static func euclideanDistance(_ a: [Float], _ b: [Float]) -> Float {
        let count = min(a.count, b.count)
        guard count > 0, a.count == b.count else { return .greatestFiniteMagnitude }
        var sum: Float = 0
        for i in 0..<count {
            let d = a[i] - b[i]
            sum += d * d
        }
        return sum.squareRoot()
    }
}
