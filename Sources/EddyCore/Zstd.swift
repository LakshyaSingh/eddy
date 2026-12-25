import Foundation

/// A compact Zstandard decoder (RFC 8878). Codex compresses older sessions to `.jsonl.zst` and
/// macOS ships no public zstd API, so this avoids depending on a Homebrew install.
/// Dictionaries are not supported and checksums are skipped; Codex uses neither.
public enum Zstd {
    public enum Failure: Error { case truncated, corrupt(String), unsupported(String) }

    public static func decompress(_ data: Data) throws -> Data {
        var decoder = Decoder(src: [UInt8](data))
        return Data(try decoder.run())
    }
}

/// Reads bits from the end of a byte range towards its start, as FSE and Huffman streams require.
private struct ReverseBits {
    let src: [UInt8]
    let start: Int
    /// Bits left. Goes negative when a stream is read past its beginning, which yields zeros.
    var remaining: Int

    init(_ src: [UInt8], _ start: Int, _ end: Int) throws {
        guard end > start, end <= src.count, src[end - 1] != 0 else { throw Zstd.Failure.corrupt("bitstream") }
        self.src = src
        self.start = start
        remaining = (end - start) * 8 - src[end - 1].leadingZeroBitCount - 1
    }

    /// The `n` bits below the cursor, without consuming them.
    func peek(_ n: Int) -> Int {
        if n == 0 { return 0 }
        let low = remaining - n
        var value: UInt64 = 0
        let first = max(low, 0)
        if remaining > 0 {
            let firstByte = first >> 3, lastByte = (remaining - 1) >> 3
            var i = lastByte
            while i >= firstByte { value = value << 8 | UInt64(src[start + i]); i -= 1 }
            value >>= UInt64(first & 7)
            value &= (1 << UInt64(remaining - first)) - 1
        }
        if low < 0 { value <<= UInt64(-low) }
        return Int(value)
    }

    mutating func read(_ n: Int) -> Int {
        let v = peek(n)
        remaining -= n
        return v
    }
}

private struct FSETable {
    var log = 0
    var symbol: [UInt8] = []
    var bits: [UInt8] = []
    var base: [Int] = []

    init(rle: UInt8) { symbol = [rle]; bits = [0]; base = [0] }

    init(counts: [Int], log: Int) {
        self.log = log
        let size = 1 << log
        symbol = .init(repeating: 0, count: size)
        bits = .init(repeating: 0, count: size)
        base = .init(repeating: 0, count: size)
        var next = counts
        var high = size - 1
        for (s, c) in counts.enumerated() where c == -1 {
            symbol[high] = UInt8(s)
            high -= 1
            next[s] = 1
        }
        let step = (size >> 1) + (size >> 3) + 3
        var pos = 0
        for (s, c) in counts.enumerated() where c > 0 {
            for _ in 0..<c {
                symbol[pos] = UInt8(s)
                repeat { pos = (pos + step) & (size - 1) } while pos > high
            }
        }
        for i in 0..<size {
            let s = Int(symbol[i])
            let x = next[s]
            next[s] += 1
            let n = log - (Int.bitWidth - 1 - x.leadingZeroBitCount)
            bits[i] = UInt8(n)
            base[i] = (x << n) - size
        }
    }
}

private struct HuffmanTable {
    var maxBits = 0
    var symbol: [UInt8] = []
    var length: [UInt8] = []

    init(weights: [Int]) throws {
        var w = weights
        var sum = 0
        for x in w where x > 0 { sum += 1 << (x - 1) }
        guard sum > 0 else { throw Zstd.Failure.corrupt("huffman weights") }
        maxBits = Int.bitWidth - sum.leadingZeroBitCount
        let left = (1 << maxBits) - sum
        guard left > 0, left & (left - 1) == 0, maxBits <= 11 else { throw Zstd.Failure.corrupt("huffman weights") }
        w.append(left.trailingZeroBitCount + 1)
        symbol = .init(repeating: 0, count: 1 << maxBits)
        length = symbol
        var at = 0
        for weight in 1...maxBits {
            for (s, x) in w.enumerated() where x == weight {
                for _ in 0..<(1 << (weight - 1)) {
                    symbol[at] = UInt8(s)
                    length[at] = UInt8(maxBits + 1 - weight)
                    at += 1
                }
            }
        }
    }
}

private struct Decoder {
    let src: [UInt8]
    var p = 0
    var out: [UInt8] = []

    var huffman: HuffmanTable?
    var tables: [FSETable?] = [nil, nil, nil]
    var reps = [1, 4, 8]

    init(src: [UInt8]) { self.src = src }

    static let defaults: [FSETable] = [
        FSETable(counts: [4, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 2, 1, 1, 1, 1, 1,
                          -1, -1, -1, -1], log: 6),
        FSETable(counts: [1, 1, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1], log: 5),
        FSETable(counts: [1, 4, 3, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
                          1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1, -1, -1], log: 6),
    ]
    static let litBits = [Int](repeating: 0, count: 16) + [1, 1, 1, 1, 2, 2, 3, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
    static let litBase = Array(0..<16) + [16, 18, 20, 22, 24, 28, 32, 40, 48, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384, 32768, 65536]
    static let matchBits = [Int](repeating: 0, count: 32) + [1, 1, 1, 1, 2, 2, 3, 3, 4, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
    static let matchBase = Array(3..<35) + [35, 37, 39, 41, 43, 47, 51, 59, 67, 83, 99, 131, 259, 515, 1027, 2051, 4099, 8195, 16387, 32771, 65539]

    func need(_ n: Int) throws { if n < 0 || p + n > src.count { throw Zstd.Failure.truncated } }

    mutating func le(_ n: Int) throws -> Int {
        try need(n)
        var v = 0
        for i in 0..<n { v |= Int(src[p + i]) << (8 * i) }
        p += n
        return v
    }

    mutating func run() throws -> [UInt8] {
        while p < src.count {
            let magic = try le(4)
            if magic & 0xFFFF_FFF0 == 0x184D_2A50 {
                let n = try le(4)
                try need(n)
                p += n
                continue
            }
            guard magic == 0xFD2F_B528 else { throw Zstd.Failure.corrupt("magic") }
            try frame()
        }
        return out
    }

    mutating func frame() throws {
        let d = try le(1)
        let single = d & 0x20 != 0
        if !single { _ = try le(1) }
        if try le([0, 1, 2, 4][d & 3]) != 0 { throw Zstd.Failure.unsupported("dictionary") }
        let sizeBytes = [single ? 1 : 0, 2, 4, 8][d >> 6]
        if sizeBytes > 0 {
            let size = try le(sizeBytes)
            if size > 0, size < 1 << 30 { out.reserveCapacity(out.count + size + 256) }
        }
        huffman = nil
        tables = [nil, nil, nil]
        reps = [1, 4, 8]
        let frameStart = out.count
        while true {
            let h = try le(3)
            let size = h >> 3
            switch (h >> 1) & 3 {
            case 0:
                try need(size)
                out.append(contentsOf: src[p..<p + size])
                p += size
            case 1:
                let b = UInt8(try le(1))
                out.append(contentsOf: repeatElement(b, count: size))
            case 2:
                try need(size)
                let end = p + size
                try block(end: end, frameStart: frameStart)
                p = end
            default: throw Zstd.Failure.corrupt("block type")
            }
            if h & 1 == 1 { break }
        }
        if d & 4 != 0 { _ = try le(4) }
    }

    mutating func block(end: Int, frameStart: Int) throws {
        let literals = try readLiterals(end: end)
        try sequences(literals, end: end, frameStart: frameStart)
    }

    // MARK: Literals

    mutating func readLiterals(end: Int) throws -> [UInt8] {
        try need(1)
        let b0 = Int(src[p])
        let type = b0 & 3, format = (b0 >> 2) & 3
        if type < 2 {
            let size: Int
            switch format {
            case 1: size = try le(2) >> 4
            case 3: size = try le(3) >> 4
            default: size = try le(1) >> 3
            }
            if type == 1 { return .init(repeating: UInt8(try le(1)), count: size) }
            try need(size)
            defer { p += size }
            return Array(src[p..<p + size])
        }
        let headerBytes = [3, 3, 4, 5][format], bits = [10, 10, 14, 18][format]
        let h = try le(headerBytes) >> 4
        let size = h & ((1 << bits) - 1), packed = h >> bits
        let stop = p + packed
        guard stop <= end else { throw Zstd.Failure.truncated }
        if type == 2 { huffman = try readHuffman(end: stop) }
        guard let table = huffman else { throw Zstd.Failure.corrupt("missing huffman table") }

        var result: [UInt8] = []
        result.reserveCapacity(size)
        if format == 0 {
            try decodeHuffman(table, p, stop, count: size, into: &result)
        } else {
            let a = try le(2), b = try le(2), c = try le(2)
            let each = (size + 3) / 4
            var at = p
            for n in [a, b, c] {
                guard at + n <= stop else { throw Zstd.Failure.truncated }
                try decodeHuffman(table, at, at + n, count: each, into: &result)
                at += n
            }
            try decodeHuffman(table, at, stop, count: size - 3 * each, into: &result)
        }
        p = stop
        return result
    }

    func decodeHuffman(_ t: HuffmanTable, _ start: Int, _ end: Int, count: Int, into result: inout [UInt8]) throws {
        guard count >= 0 else { throw Zstd.Failure.corrupt("literal size") }
        var bits = try ReverseBits(src, start, end)
        for _ in 0..<count {
            let i = bits.peek(t.maxBits)
            result.append(t.symbol[i])
            bits.remaining -= Int(t.length[i])
        }
        guard bits.remaining == 0 else { throw Zstd.Failure.corrupt("huffman stream") }
    }

    mutating func readHuffman(end: Int) throws -> HuffmanTable {
        let header = try le(1)
        var weights: [Int] = []
        if header >= 128 {
            let n = header - 127
            try need((n + 1) / 2)
            for i in 0..<n {
                let b = Int(src[p + i / 2])
                weights.append(i % 2 == 0 ? b >> 4 : b & 15)
            }
            p += (n + 1) / 2
        } else {
            let stop = p + header
            guard stop <= end else { throw Zstd.Failure.truncated }
            let t = try readFSE(maxLog: 6, end: stop)
            var bits = try ReverseBits(src, p, stop)
            var a = bits.read(t.log), b = bits.read(t.log)
            while true {
                weights.append(Int(t.symbol[a]))
                a = t.base[a] + bits.read(Int(t.bits[a]))
                if bits.remaining < 0 { weights.append(Int(t.symbol[b])); break }
                weights.append(Int(t.symbol[b]))
                b = t.base[b] + bits.read(Int(t.bits[b]))
                if bits.remaining < 0 { weights.append(Int(t.symbol[a])); break }
                guard weights.count < 256 else { throw Zstd.Failure.corrupt("huffman weights") }
            }
            p = stop
        }
        return try HuffmanTable(weights: weights)
    }

    // MARK: FSE

    mutating func readFSE(maxLog: Int, end: Int) throws -> FSETable {
        let start = p
        var bit = 0
        func peek(_ n: Int) -> Int {
            var v = 0
            for i in 0..<n {
                let byte = start + (bit + i) >> 3
                if byte < end, src[byte] >> UInt8((bit + i) & 7) & 1 == 1 { v |= 1 << i }
            }
            return v
        }
        let log = peek(4) + 5
        bit = 4
        guard log <= maxLog else { throw Zstd.Failure.corrupt("fse log") }
        var left = (1 << log) + 1
        var counts: [Int] = []
        while left > 1 {
            let n = Int.bitWidth - left.leadingZeroBitCount
            // Values below `short` fit in one bit fewer.
            let short = (1 << n) - 1 - left
            var v = peek(n)
            let low = v & ((1 << (n - 1)) - 1)
            if low < short {
                v = low
                bit += n - 1
            } else {
                if v >= 1 << (n - 1) { v -= short }
                bit += n
            }
            let count = v - 1
            left -= abs(count)
            counts.append(count)
            if count == 0 {
                while true {
                    let r = peek(2)
                    bit += 2
                    counts.append(contentsOf: repeatElement(0, count: r))
                    if r != 3 { break }
                }
            }
            guard counts.count <= 256, left >= 1 else { throw Zstd.Failure.corrupt("fse counts") }
        }
        p = start + (bit + 7) / 8
        guard p <= end else { throw Zstd.Failure.truncated }
        return FSETable(counts: counts, log: log)
    }

    // MARK: Sequences

    mutating func sequences(_ literals: [UInt8], end: Int, frameStart: Int) throws {
        var count = try le(1)
        if count == 0 { out.append(contentsOf: literals); return }
        if count == 255 { count = try le(2) + 0x7F00 } else if count > 127 { count = (count - 128) << 8 + (try le(1)) }

        let modes = try le(1)
        for (i, maxLog) in [9, 8, 9].enumerated() {
            switch (modes >> (6 - 2 * i)) & 3 {
            case 0: tables[i] = Self.defaults[i]
            case 1: tables[i] = FSETable(rle: UInt8(try le(1)))
            case 2: tables[i] = try readFSE(maxLog: maxLog, end: end)
            default: break
            }
        }
        guard let ll = tables[0], let of = tables[1], let ml = tables[2] else { throw Zstd.Failure.corrupt("missing table") }

        var bits = try ReverseBits(src, p, end)
        var ls = bits.read(ll.log), os = bits.read(of.log), ms = bits.read(ml.log)
        var lit = 0
        for i in 0..<count {
            let oc = Int(of.symbol[os]), mc = Int(ml.symbol[ms]), lc = Int(ll.symbol[ls])
            guard oc < 32, mc < 53, lc < 36 else { throw Zstd.Failure.corrupt("sequence code") }
            let offsetValue = 1 << oc + bits.read(oc)
            let match = Self.matchBase[mc] + bits.read(Self.matchBits[mc])
            let run = Self.litBase[lc] + bits.read(Self.litBits[lc])

            let offset: Int
            if offsetValue > 3 {
                offset = offsetValue - 3
                reps = [offset, reps[0], reps[1]]
            } else {
                let index = offsetValue - 1 + (run == 0 ? 1 : 0)
                switch index {
                case 0: offset = reps[0]
                case 1: offset = reps[1]; reps = [offset, reps[0], reps[2]]
                case 2: offset = reps[2]; reps = [offset, reps[0], reps[1]]
                default: offset = reps[0] - 1; reps = [offset, reps[0], reps[1]]
                }
            }
            if i < count - 1 {
                ls = ll.base[ls] + bits.read(Int(ll.bits[ls]))
                ms = ml.base[ms] + bits.read(Int(ml.bits[ms]))
                os = of.base[os] + bits.read(Int(of.bits[os]))
            }
            guard bits.remaining >= 0, lit + run <= literals.count else { throw Zstd.Failure.corrupt("sequence") }
            out.append(contentsOf: literals[lit..<lit + run])
            lit += run
            guard offset > 0, offset <= out.count - frameStart else { throw Zstd.Failure.corrupt("offset") }
            var from = out.count - offset
            for _ in 0..<match { out.append(out[from]); from += 1 }
        }
        out.append(contentsOf: literals[lit...])
    }
}
