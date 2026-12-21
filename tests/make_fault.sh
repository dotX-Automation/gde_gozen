#!/usr/bin/env bash
# Builds $WORK/fault/libnvcuvid.so.1, a test-only shim that forwards to the system libnvcuvid and fails cuvidDecodePicture from call FAULT_AT on (FAULT_COUNT calls, default all). Needs gcc and the NVIDIA driver. Use it with LD_LIBRARY_PATH=$WORK/fault; FAULT_SLEEP_MS=t stalls those calls t ms and lets them succeed, creating the file FAULT_MARK (when set) as each stall starts.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
real=$(ldconfig -p | awk '/libnvcuvid\.so\.1 .*x86-64/ && !f {print $NF; f=1}')
[ -n "$real" ] || { echo "libnvcuvid.so.1 not found (NVIDIA driver missing)"; exit 1; }
mkdir -p "$FAULT"
cat > "$FAULT/shim.c" <<'SHIM'
/* Test-only libnvcuvid.so.1: forwards to the system library and fails cuvidDecodePicture from call FAULT_AT on.
   x86_64 SysV: every forwarded function takes at most 6 integer-class arguments. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
typedef long (*fn)(long, long, long, long, long, long);
static fn get(const char* name) {
	static void* real;
	if (!real)
		real = dlopen(REAL_PATH, RTLD_NOW | RTLD_LOCAL);
	return real ? (fn)dlsym(real, name) : NULL;
}
#define FWD(name) \
	long name(long a, long b, long c, long d, long e, long f) { \
		static fn p; \
		if (!p) p = get(#name); \
		return p(a, b, c, d, e, f); \
	}
FWD(cuvidGetDecoderCaps) FWD(cuvidCreateDecoder) FWD(cuvidDestroyDecoder) FWD(cuvidGetDecodeStatus)
FWD(cuvidReconfigureDecoder) FWD(cuvidMapVideoFrame64) FWD(cuvidUnmapVideoFrame64) FWD(cuvidMapVideoFrame)
FWD(cuvidUnmapVideoFrame) FWD(cuvidCtxLockCreate) FWD(cuvidCtxLockDestroy) FWD(cuvidCtxLock) FWD(cuvidCtxUnlock)
FWD(cuvidCreateVideoSource) FWD(cuvidCreateVideoSourceW) FWD(cuvidDestroyVideoSource) FWD(cuvidSetVideoSourceState)
FWD(cuvidGetVideoSourceState) FWD(cuvidGetSourceVideoFormat) FWD(cuvidGetSourceAudioFormat)
FWD(cuvidCreateVideoParser) FWD(cuvidParseVideoData) FWD(cuvidDestroyVideoParser)
long cuvidDecodePicture(long a, long b, long c, long d, long e, long f) {
	static fn p;
	static long n, at = -1, count;
	if (at < 0) {
		at = getenv("FAULT_AT") ? atol(getenv("FAULT_AT")) : 0;
		count = getenv("FAULT_COUNT") ? atol(getenv("FAULT_COUNT")) : 1L << 40;
	}
	if (!p) p = get("cuvidDecodePicture");
	n++;
	if (at > 0 && n >= at && n < at + count) {
		if (n == at) fprintf(stderr, "FAULT injected from cuvidDecodePicture call %ld\n", n);
		if (getenv("FAULT_SLEEP_MS")) {
			FILE* mark = getenv("FAULT_MARK") ? fopen(getenv("FAULT_MARK"), "w") : NULL;
			if (mark)
				fclose(mark);
			usleep(atol(getenv("FAULT_SLEEP_MS")) * 1000);
			return p(a, b, c, d, e, f);
		}
		return 999;
	}
	return p(a, b, c, d, e, f);
}
SHIM
gcc -O1 -shared -fPIC -DREAL_PATH="\"$real\"" -o "$FAULT/libnvcuvid.so.1" "$FAULT/shim.c" -ldl
echo "built $FAULT/libnvcuvid.so.1 (forwards to $real)"
