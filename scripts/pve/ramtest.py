#!/usr/bin/env python3
# 内存稳定性快速压测：分配块 -> 逐页写模式 -> 读回校验 -> 释放
import sys, time, mmap

GB = 1024 ** 3
TOTAL = int(sys.argv[1]) if len(sys.argv) > 1 else 6
PAGE = mmap.PAGESIZE
t0 = time.time()
bufs = []
try:
    for i in range(TOTAL):
        b = bytearray(GB)
        mv = memoryview(b)
        pat = bytes([i & 0xFF]) * 64
        for off in range(0, GB, PAGE):
            mv[off:off + 64] = pat
            mv[off + PAGE - 64:off + PAGE] = pat
        bufs.append(b)
        print("alloc+write %d GB done %.1fs" % (i + 1, time.time() - t0), flush=True)
    errs = 0
    for i, b in enumerate(bufs):
        mv = memoryview(b)
        pat = bytes([i & 0xFF]) * 64
        for off in range(0, GB, PAGE):
            if bytes(mv[off:off + 64]) != pat or bytes(mv[off + PAGE - 64:off + PAGE]) != pat:
                errs += 1
                if errs <= 5:
                    print("MISMATCH at GB%d off %d" % (i, off))
    print("verify done errs=%d %.1fs" % (errs, time.time() - t0), flush=True)
finally:
    for b in bufs:
        del b
print("freed, total %.1fs" % (time.time() - t0))
