# nvmsync.py DEV OUTDIR: pull the modem's NVM records over ARI, like iOS does at
# shutdown (ICEStateMachinePerformSnapshot). Saves OUTDIR/<file id>.hdr and .bin.
import os, sys, time, select, struct
from atari import frame, parse

if len(sys.argv) != 3:
    sys.exit('usage: nvmsync.py /dev/wwan0xmmrpc0 OUTDIR')
fd = os.open(sys.argv[1], os.O_RDWR)
out = sys.argv[2]; os.makedirs(out, exist_ok=True)
seq = 0

def req(mid, tlvs=(), wait=10):
    global seq
    seq += 1
    os.write(fd, frame(0x3e, mid, seq, list(tlvs)))
    end = time.time() + wait
    while time.time() < end:
        if not select.select([fd], [], [], 0.3)[0]:
            continue
        r = None
        for gid, m, tlv, v in parse(os.read(fd, 65536)):
            if gid == 0x3e and m == mid + 0x100:
                r = r if r is not None else {}
                if tlv:
                    r[tlv] = v
            else:
                print('other', hex(gid), hex(m), tlv, v[:16].hex())
        if r is not None:
            return r
    sys.exit('no reply to 0x%x' % mid)

u32 = lambda v: struct.pack('<I', v)
word = lambda r, t: struct.unpack('<I', r[t][:4])[0] if t in r else None
# iOS order at shutdown: stop the stack (0x10d, 2), register (0x106), snapshot (0x107)
print('shutdown', req(0x10d, [(1, u32(2))], 60))
print('config', req(0x106, [(1, u32(1))]))
r = req(0x107, [(1, u32(0x28)), (2, u32(1)), (3, u32(0xb)), (4, u32(0))], 90)
print('snapshot status', word(r, 1), 'updates', word(r, 2))
while True:
    r = req(0x109)
    if word(r, 1) != 0 or 2 not in r:
        print('no more updates', {k: v[:16].hex() for k, v in r.items()})
        break
    hdr = r[2]
    fid, size = struct.unpack_from('<I', hdr, 0x24)[0], struct.unpack_from('<I', hdr, 0x44)[0]
    data = b''
    while len(data) < size:
        c = req(0x104)
        if word(c, 1) != 0:
            sys.exit('read failed %r' % c)
        chunk = c.get(3, b'')[:word(c, 2) or 0]
        if not chunk:
            sys.exit('empty chunk %r' % c)
        data += chunk
    open('%s/%d.hdr' % (out, fid), 'wb').write(hdr)
    open('%s/%d.bin' % (out, fid), 'wb').write(data[:size])
    print('file', fid, 'size', size, 'got', len(data), 'magic', data[:4].hex())
    print('ack', req(0x108))
