# replay.py DEV FILE: send ARI requests (one hex frame per line, as libARI
# logs them with private data on) and print what comes back. Used to replay
# iOS's baseband boot handshake from Linux.
import os, sys, time, select
from atari import parse

fd = os.open(sys.argv[1], os.O_RDWR)
for line in open(sys.argv[2]):
    frame = bytes.fromhex(line.strip())
    os.write(fd, frame)
    end = time.time() + 0.3
    while time.time() < end:
        if select.select([fd], [], [], 0.05)[0]:
            for g, m, tlv, v in parse(os.read(fd, 65536)):
                if tlv <= 1:
                    print('%d-%03x %d %s' % (g, m, tlv, v[:8].hex()), flush=True)
print('replayed', flush=True)
