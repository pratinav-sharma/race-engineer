import Foundation

// Test builds only. Writes down what was heard, what was said and why something stayed
// silent, next to a thinned race recording, so a problem can be replayed afterwards.
// Everything stays on the phone, in Files, under Apex. Released apps never make these files.
final class RadioLog {
    #if DEBUG
    static let enabled = true
    #else
    static let enabled = false
    #endif
    static let keep = 4 // Races of each kind.

    private let folder: URL
    private let queue = DispatchQueue(label:"radio.log",qos:.utility)
    private var text: FileHandle?, packets: FileHandle?
    private var began = 0.0, written = 0
    private var waiting = Data()
    private var sent = [UInt8:Double]()
    private var last = ""

    init(folder: URL = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("Test logs",isDirectory:true)) {
        self.folder = folder
    }

    func open(at time: Double, name: String) {
        guard Self.enabled else { return }
        close()
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        for kind in ["txt","bin"] {
            // Names start with the date, so sorting puts the oldest first.
            let old = ((try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? [])
                .filter { $0.pathExtension == kind }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            for file in old.dropLast(Self.keep-1) { try? FileManager.default.removeItem(at:file) }
        }
        func create(_ kind: String) -> FileHandle? {
            let file = folder.appendingPathComponent(name+"."+kind)
            return FileManager.default.createFile(atPath:file.path,contents:nil) ? try? FileHandle(forWritingTo:file) : nil
        }
        text = create("txt")
        packets = create("bin")
        began = time
        written = 0
        sent = [:]
        last = ""
    }
    var isOpen: Bool { text != nil }

    func note(_ line: String, at time: Double) {
        guard let text, line != last else { return } // The same state every tick is one entry.
        last = line
        let entry = String(format:"%7.1f  ",time-began)+line+"\n"
        queue.async { try? text.write(contentsOf:Data(entry.utf8)) }
    }

    // A few packets a second is enough to replay every decision. Events are always kept.
    func packet(_ data: Data, at time: Double) {
        guard packets != nil, data.count > 29, written < 150_000_000 else { return }
        let id = data[data.startIndex+6]
        guard ![0,13].contains(id) else { return }
        if id != 3, let seen = sent[id], time-seen < (id == 2 || id == 6 ? 0.2 : 0.9) { return }
        sent[id] = time
        var ms = UInt32(truncatingIfNeeded:UInt64(max(0,time-began)*1000)).littleEndian
        var size = UInt16(data.count).littleEndian
        withUnsafeBytes(of:&ms) { waiting.append(contentsOf:$0) }
        withUnsafeBytes(of:&size) { waiting.append(contentsOf:$0) }
        waiting.append(data)
        if waiting.count >= 65_536 { flush() }
    }
    private func flush() {
        guard let packets, !waiting.isEmpty else { return }
        let block = waiting
        written += block.count
        waiting = Data()
        queue.async { try? packets.write(contentsOf:block) }
    }
    func close() {
        flush()
        let files = [text,packets]
        text = nil
        packets = nil
        queue.async { files.forEach { try? $0?.close() } }
    }
    func wait() { queue.sync {} } // For tests.
}
