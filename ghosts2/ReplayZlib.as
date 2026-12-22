#if MP4 || TURBO
// Bounded RFC 1950/1951 reader for the vehicle samples inside a replay.
class ReplayDeflate {
    ReplayGbxBody@ input;
    uint at, end, bits, available;
    bool failed;
    array<uint8> output;
    uint written, nextYield = 8192;

    ReplayDeflate(ReplayGbxBody@ body, uint start, uint limit, uint size) {
        @input = body;
        at = start;
        end = limit;
        output.Resize(size);
    }

    uint Peek(uint count) {
        while (available < count && at < end) {
            bits |= uint(input.bytes[at++]) << available;
            available += 8;
        }
        return bits & ((1 << count) - 1);
    }

    void Drop(uint count) {
        if (count > available) { failed = true; return; }
        available -= count;
        bits >>= count;
    }

    uint Read(uint count) {
        uint value = Peek(count);
        Drop(count);
        return value;
    }

    void Put(uint8 value) {
        output[written++] = value;
        if (written >= nextYield) {
            nextYield = written + 8192;
            yield();
        }
    }
}

class ReplayHuffman {
    array<uint> codes;
    uint width;

    bool Build(const array<uint> &in lengths) {
        array<uint> counts(16), nextCode(16);
        for (uint i = 0; i < lengths.Length; i++) {
            uint length = lengths[i];
            if (length == 0) continue;
            counts[length]++;
            width = Math::Max(width, length);
        }
        if (width == 0) return true; // A literal-only block can omit distances.
        uint code = 0;
        for (uint length = 1; length <= width; length++) {
            code = (code + counts[length - 1]) << 1;
            if (code + counts[length] > (uint(1) << length)) return false;
            nextCode[length] = code;
        }
        codes.Resize(1 << width);
        for (uint symbol = 0; symbol < lengths.Length; symbol++) {
            uint length = lengths[symbol];
            if (length == 0) continue;
            code = nextCode[length]++;
            uint reversed = 0;
            for (uint bit = 0; bit < length; bit++) reversed = (reversed << 1) | ((code >> bit) & 1);
            for (uint i = reversed; i < codes.Length; i += 1 << length)
                codes[i] = (symbol << 4) | length;
        }
        return true;
    }

    uint Read(ReplayDeflate@ input) {
        if (width == 0) { input.failed = true; return 0; }
        uint entry = codes[input.Peek(width)];
        if (entry == 0) { input.failed = true; return 0; }
        input.Drop(entry & 15);
        return entry >> 4;
    }
}

const array<uint> ReplayDeflateCodeOrder = {16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15};
const array<uint> ReplayDeflateLengthBase = {3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27,
    31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258};

bool ReplayDeflate_Trees(ReplayDeflate@ stream, uint type, ReplayHuffman@ literals, ReplayHuffman@ distances) {
    if (type == 1) {
        array<uint> sizes(288, 8), offsets(32, 5);
        for (uint i = 144; i < 256; i++) sizes[i] = 9;
        for (uint i = 256; i < 280; i++) sizes[i] = 7;
        return literals.Build(sizes) && distances.Build(offsets);
    }
    uint literalCount = 257 + stream.Read(5);
    uint distanceCount = 1 + stream.Read(5);
    uint codeCount = 4 + stream.Read(4);
    if (literalCount > 286) return false;
    array<uint> codeLengths(19);
    for (uint i = 0; i < codeCount; i++) codeLengths[ReplayDeflateCodeOrder[i]] = stream.Read(3);
    ReplayHuffman lengths;
    if (!lengths.Build(codeLengths)) return false;
    array<uint> sizes(literalCount + distanceCount);
    for (uint i = 0; i < sizes.Length && !stream.failed;) {
        uint symbol = lengths.Read(stream);
        if (symbol < 16) { sizes[i++] = symbol; continue; }
        if (symbol == 16 && i == 0) return false;
        uint value = symbol == 16 ? sizes[i - 1] : 0;
        uint repeat = symbol == 18 ? 11 + stream.Read(7) : 3 + stream.Read(symbol == 16 ? 2 : 3);
        if (repeat > sizes.Length - i) return false;
        for (uint j = 0; j < repeat; j++) sizes[i++] = value;
    }
    if (stream.failed || sizes[256] == 0) return false;
    array<uint> literalSizes(literalCount), distanceSizes(distanceCount);
    for (uint i = 0; i < literalCount; i++) literalSizes[i] = sizes[i];
    for (uint i = 0; i < distanceCount; i++) distanceSizes[i] = sizes[literalCount + i];
    return literals.Build(literalSizes) && distances.Build(distanceSizes);
}

bool ReplayDeflate_Block(ReplayDeflate@ stream, uint type) {
    uint size = stream.output.Length;
    if (type == 0) {
        stream.Drop(stream.available & 7);
        uint count = stream.Read(16);
        if ((count ^ stream.Read(16)) != 65535 || count > size - stream.written) return false;
        for (uint i = 0; i < count && !stream.failed; i++) stream.Put(uint8(stream.Read(8)));
        return !stream.failed;
    }
    if (type == 3) return false;
    ReplayHuffman literals, distances;
    if (!ReplayDeflate_Trees(stream, type, literals, distances)) return false;
    while (!stream.failed) {
        uint symbol = literals.Read(stream);
        if (stream.failed) return false;
        if (symbol == 256) return true;
        if (symbol < 256) {
            if (stream.written == size) return false;
            stream.Put(uint8(symbol));
            continue;
        }
        uint slot = symbol - 257;
        if (slot >= ReplayDeflateLengthBase.Length) return false;
        uint extra = slot >= 8 && slot < 28 ? (slot >> 2) - 1 : 0;
        uint count = ReplayDeflateLengthBase[slot] + stream.Read(extra);
        uint offset = distances.Read(stream);
        if (offset >= 30) return false;
        extra = offset >= 4 ? (offset >> 1) - 1 : 0;
        uint distance = offset < 4 ? offset + 1
            : ((2 + (offset & 1)) << extra) + 1 + stream.Read(extra);
        if (stream.failed || distance > stream.written || count > size - stream.written) return false;
        for (uint i = 0; i < count; i++) stream.Put(stream.output[stream.written - distance]);
    }
    return false;
}

ReplayDeflate@ ReplayZlib_Decode(ReplayGbxBody@ body, uint start, uint stored, uint size) {
    if (stored < 8 || size == 0 || size > ReplayGbxMaxBytes || stored > body.bytes.Length - start) return null;
    uint cmf = body.bytes[start], flags = body.bytes[start + 1];
    if ((cmf & 15) != 8 || (cmf >> 4) > 7 || (flags & 32) != 0 || ((cmf << 8) | flags) % 31 != 0)
        return null;
    uint end = start + stored - 4;
    ReplayDeflate stream(body, start + 2, end, size);
    bool last;
    uint blocks = 0;
    do {
        if ((++blocks & 31) == 0) yield();
        last = stream.Read(1) != 0;
        if (!ReplayDeflate_Block(stream, stream.Read(2)) || stream.failed) return null;
    } while (!last);
    if (stream.written != size || stream.at != end || stream.available >= 8) return null;
    uint sum1 = 1, sum2 = 0;
    for (uint i = 0; i < size; i++) {
        sum1 = (sum1 + stream.output[i]) % 65521;
        sum2 = (sum2 + sum1) % 65521;
        if ((i & 16383) == 16383) yield();
    }
    uint checksum = (uint(body.bytes[end]) << 24) | (uint(body.bytes[end + 1]) << 16)
        | (uint(body.bytes[end + 2]) << 8) | body.bytes[end + 3];
    if (checksum != ((sum2 << 16) | sum1)) return null;
    return stream;
}
#endif
