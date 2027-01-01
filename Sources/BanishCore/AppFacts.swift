import Foundation

/// Reads the CPU architectures a Mach-O executable carries, without loading it.
public enum MachO {
    /// Label for a plain `Data` header: "Universal", "Apple silicon" or "Intel".
    public static func architectures(of data: Data) -> String? {
        let bytes = [UInt8](data.prefix(4096))
        guard bytes.count >= 8 else { return nil }

        func u32(_ offset: Int, big: Bool) -> UInt32? {
            guard offset >= 0, offset + 4 <= bytes.count else { return nil }
            let value = (UInt32(bytes[offset]) << 24) | (UInt32(bytes[offset + 1]) << 16) |
                (UInt32(bytes[offset + 2]) << 8) | UInt32(bytes[offset + 3])
            return big ? value : value.byteSwapped
        }

        let be = u32(0, big: true) ?? 0
        let le = u32(0, big: false) ?? 0
        var cputypes: [UInt32] = []

        switch be {
        case 0xcafebabe, 0xcafebabf: // FAT_MAGIC, FAT_MAGIC_64 (big-endian)
            let is64 = be == 0xcafebabf
            let stride = is64 ? 32 : 20
            let count = Int(u32(4, big: true) ?? 0)
            guard (1...20).contains(count) else { return nil }
            for index in 0..<count {
                if let type = u32(8 + index * stride, big: true) { cputypes.append(type) }
            }
        case 0xfeedface, 0xfeedfacf: // byte-swapped thin header (big-endian file)
            if let type = u32(4, big: true) { cputypes.append(type) }
        default:
            switch le {
            case 0xfeedface, 0xfeedfacf: // thin header (little-endian, all Apple Silicon / Intel)
                if let type = u32(4, big: false) { cputypes.append(type) }
            default:
                return nil
            }
        }

        var names = Set<String>()
        for type in cputypes {
            switch type {
            case 0x0100000c, 0x0200000c: names.insert("arm64")
            case 0x01000007, 0x00000007: names.insert("x86_64")
            case 0x0000000c: names.insert("arm")
            case 0x00000012, 0x01000012: names.insert("ppc")
            default: break
            }
        }

        if names.contains("arm64") && names.contains("x86_64") { return "Universal" }
        if names == ["arm64"] { return "Apple silicon" }
        if names == ["x86_64"] { return "Intel" }
        if names.isEmpty { return nil }
        return names.sorted().joined(separator: " + ")
    }

    /// Reads the first pages of a file and labels it.
    public static func architectures(at url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 4096), !data.isEmpty else { return nil }
        return architectures(of: data)
    }
}
