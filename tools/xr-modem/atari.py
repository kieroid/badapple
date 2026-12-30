# atari.py DEV CMD...: send AT commands over ARI (CsiIceAtExtReq) and print replies.
# DEV is the ARI port, /dev/wwan0xmmrpc0. Frame layout in docs/modem.md.
import os, sys, time, select, struct

def frame(gid, mid, seq, tlvs, ctx=0x7f01):
    p = b''.join(struct.pack('<I', (i << 1) | (len(v) << 18)) + v for i, v in tlvs)
    w1 = (gid << 3) | ((seq & 0xff) << 9) | (len(p) << 17)
    w2 = ((seq >> 8) & 7) | (mid << 6) | (ctx << 17)
    return b'\xde\xc0\x7e\xab' + struct.pack('<II', w1, w2) + p

def parse(d):
    while len(d) >= 12 and d[:4] == b'\xde\xc0\x7e\xab':
        w1, w2 = struct.unpack_from('<II', d, 4)
        n = w1 >> 17; p = d[12:12 + n]; d = d[12 + n:]
        if not p:  # a reply with no TLVs, reported as TLV 0
            yield (w1 >> 3) & 0x3f, (w2 >> 6) & 0x3ff, 0, b''
        while len(p) >= 4:
            h = struct.unpack_from('<I', p)[0]; l = h >> 18
            yield (w1 >> 3) & 0x3f, (w2 >> 6) & 0x3ff, (h >> 1) & 0x1ff, p[4:4 + l]
            p = p[4 + l:]

if __name__ == '__main__':
    assert list(parse(frame(0x3e, 0x115, 1, [(1, b'ab')]))) == [(0x3e, 0x115, 1, b'ab')]
    if len(sys.argv) < 3:
        sys.exit('usage: atari.py /dev/wwan0xmmrpc0 CMD...')
    fd = os.open(sys.argv[1], os.O_RDWR)
    for seq, cmd in enumerate(sys.argv[2:], 1):
        b = (cmd + '\r').encode()
        # command in 0xc00 bytes, then length, timeout in ms, 0
        os.write(fd, frame(0x3e, 0x115, seq, [(1, b.ljust(0xc00, b'\0') + struct.pack('<III', len(b), 10000, 0))]))
        end, mid = time.time() + 12, None
        while time.time() < end:
            if not select.select([fd], [], [], 0.3)[0]:
                continue
            for gid, mid, tlv, v in parse(os.read(fd, 65536)):
                print(cmd, 'gid', hex(gid), 'mid', hex(mid), 'tlv', tlv,
                      repr(v.rstrip(b'\0')[:300]) if len(v) > 16 else v.hex())
            if mid == 0x215:
                break
