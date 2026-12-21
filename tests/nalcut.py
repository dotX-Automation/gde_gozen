import struct, sys
# Copies an MP4 (argv[1]) to argv[2] with the first NAL length of one non-reference slice sample, at or after sample
# argv[3] (0-based, decode order), set to 0x7FFFFFF0: the H.264 decoder then fails that packet (Invalid NAL unit size).
data = bytearray(open(sys.argv[1], 'rb').read())
def boxes(off, end):
    while off + 8 <= end:
        size, typ = struct.unpack('>I4s', data[off:off + 8]); hdr = 8
        if size == 1: size = struct.unpack('>Q', data[off + 8:off + 16])[0]; hdr = 16
        yield typ.decode('latin1'), off + hdr, off + size
        off += size
def find(path, off=0, end=None):
    end = len(data) if end is None else end
    for typ, s, e in boxes(off, end):
        if typ == path[0]:
            return (s, e) if len(path) == 1 else find(path[1:], s, e)
for typ, s, e in boxes(*find(['moov'])):
    if typ != 'trak': continue
    stbl = find(['mdia', 'minf', 'stbl'], s, e)
    if not stbl or not find(['stsd'], *stbl) or data[find(['stsd'], *stbl)[0] + 12:find(['stsd'], *stbl)[0] + 16] != b'avc1': continue
    st = {t: (a, b) for t, a, b in boxes(*stbl)}
    a = st['stsz'][0]; fixed, n = struct.unpack('>II', data[a + 4:a + 12])
    sizes = [fixed] * n if fixed else list(struct.unpack('>%dI' % n, data[a + 12:a + 12 + 4 * n]))
    if 'stco' in st:
        a = st['stco'][0]; m = struct.unpack('>I', data[a + 4:a + 8])[0]; chunks = struct.unpack('>%dI' % m, data[a + 8:a + 8 + 4 * m])
    else:
        a = st['co64'][0]; m = struct.unpack('>I', data[a + 4:a + 8])[0]; chunks = struct.unpack('>%dQ' % m, data[a + 8:a + 8 + 8 * m])
    a = st['stsc'][0]; k = struct.unpack('>I', data[a + 4:a + 8])[0]
    stsc = [struct.unpack('>III', data[a + 8 + 12 * i:a + 20 + 12 * i]) for i in range(k)]
    offs = []; si = 0
    for ci, co in enumerate(chunks):
        per = [spc for first, spc, _ in stsc if first <= ci + 1][-1]
        for j in range(per):
            offs.append(co); co += sizes[si]; si += 1
    for i in range(int(sys.argv[3]), n):
        o = offs[i]; end = o + sizes[i]
        while o + 5 <= end:
            ln = struct.unpack('>I', data[o:o + 4])[0]; h = data[o + 4]
            if h & 0x1f in (1, 5):
                break
            o += 4 + ln
        if h & 0x1f == 1 and (h >> 5) & 3 == 0:
            data[offs[i]:offs[i] + 4] = struct.pack('>I', 0x7FFFFFF0)
            open(sys.argv[2], 'wb').write(data)
            print("corrupted sample %d (decode order) at %d, size %d" % (i, offs[i], sizes[i]))
            sys.exit(0)
print("no non-reference slice found"); sys.exit(1)
