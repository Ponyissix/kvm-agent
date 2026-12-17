/* The screen as it is now, straight from the chip: hangs one more branch on the running capture (VIN 0/0, set up by ustreamer),
 * which hands over 1920x1080 RGB pictures. No video coding in between. */
#include <arm_neon.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include "ax_ivps_api.h"
#include "ax_sys_api.h"
#define GRP 5
#define W 1920
#define H 1080
static char why[200];
const char *pic_why(void) { return why; }
#define F(n) static __typeof__(n) *p_##n;
#define ALL F(AX_SYS_Init) F(AX_SYS_Link) F(AX_SYS_UnLink) F(AX_SYS_MmapCache) F(AX_SYS_Munmap) F(AX_SYS_MinvalidateCache) F(AX_SYS_GetCurPTS) \
	F(AX_IVPS_Init) F(AX_IVPS_CreateGrp) F(AX_IVPS_DestoryGrp) F(AX_IVPS_SetPipelineAttr) F(AX_IVPS_EnableChn) F(AX_IVPS_DisableChn) F(AX_IVPS_StartGrp) F(AX_IVPS_StopGrp) F(AX_IVPS_GetChnFrame) F(AX_IVPS_ReleaseChnFrame)
ALL
static const AX_MOD_INFO_T from = { AX_ID_VIN, 0, 0 }, to = { AX_ID_IVPS, GRP, 0 };
static int on;
#define DO(n, ...) if ((r = p_##n(__VA_ARGS__))) return snprintf(why, sizeof(why), #n ": 0x%x", r), -2

void pic_stop(void)
{
	if (!on) return;
	p_AX_SYS_UnLink(&from, &to); p_AX_IVPS_DisableChn(GRP, 0); p_AX_IVPS_StopGrp(GRP); p_AX_IVPS_DestoryGrp(GRP); on = 0;
}

int pic_start(int fps)
{
	int r; AX_IVPS_GRP_ATTR_T g = { 0 }; AX_IVPS_PIPELINE_ATTR_T a = { 0 };
	if (!p_AX_SYS_Init) {
		dlopen("libax_sys.so", RTLD_NOW | RTLD_GLOBAL);
		if (!dlopen("libax_ivps.so", RTLD_NOW | RTLD_GLOBAL)) return snprintf(why, sizeof(why), "%s", dlerror()), -1;
#undef F
#define F(n) if (!(p_##n = dlsym(RTLD_DEFAULT, #n))) return snprintf(why, sizeof(why), "no " #n), -1;
		ALL
		DO(AX_SYS_Init); DO(AX_IVPS_Init);
	}
	g.ePipeline = AX_IVPS_PIPELINE_DEFAULT; g.nInFifoDepth = 1;
	a.nOutChnNum = 1; a.nOutFifoDepth[0] = 1;
	AX_IVPS_FILTER_T *f = &a.tFilter[1][0];
	f->bEngage = AX_TRUE; f->eEngine = AX_IVPS_ENGINE_TDP; f->nDstPicWidth = W; f->nDstPicHeight = H; f->nDstPicStride = W; f->eDstPicFormat = AX_FORMAT_RGB888;  // in memory B, G, R; the other order is refused here
	if (fps > 0) { f->tFRC.fSrcFrameRate = 60; f->tFRC.fDstFrameRate = fps; }
	p_AX_IVPS_DestoryGrp(GRP);	/* left over from a run that died */
	DO(AX_IVPS_CreateGrp, GRP, &g); DO(AX_IVPS_SetPipelineAttr, GRP, &a); DO(AX_IVPS_EnableChn, GRP, 0); DO(AX_IVPS_StartGrp, GRP); on = 1; DO(AX_SYS_Link, &from, &to);
	return 0;
}

/* Blue and red change places on the way. */
static void turn(uint8_t *to, const uint8_t *from, size_t pixels)
{
	for (size_t i = 0; i + 16 <= pixels; i += 16, to += 48, from += 48) {
		__builtin_prefetch(from + 256); uint8x16x3_t v = vld3q_u8(from); uint8x16_t b = v.val[0]; v.val[0] = v.val[2]; v.val[2] = b; vst3q_u8(to, v);
	}
}

/* Copies the next picture that the chip began after this call (or any, when fresh is 0) to rgb; its age in microseconds or < 0. */
int pic_get(uint8_t *rgb, int fresh, int wait_ms)
{
	AX_VIDEO_FRAME_T f; AX_U64 t0, now; int r;
	p_AX_SYS_GetCurPTS(&t0);
	for (int i = 0; i < 12; i++) {
		memset(&f, 0, sizeof(f)); DO(AX_IVPS_GetChnFrame, GRP, 0, &f, wait_ms);
		if (!fresh || f.u64PTS + 1 >= t0) break;
		p_AX_IVPS_ReleaseChnFrame(GRP, 0, &f);
		if (i == 11) return snprintf(why, sizeof(why), "only old pictures"), -3;
	}
	AX_U32 n = f.u32PicStride[0] * 3 * f.u32Height; if (f.u32PicStride[0] >= W * 3) n /= 3;
	void *p = p_AX_SYS_MmapCache(f.u64PhyAddr[0], n);
	if (p) { p_AX_SYS_MinvalidateCache(f.u64PhyAddr[0], p, n); turn(rgb, p, W * H); p_AX_SYS_Munmap(p, n); }
	else snprintf(why, sizeof(why), "mmap %x %u", (unsigned)f.u64PhyAddr[0], n);
	snprintf(why, sizeof(why), "%ux%u stride %u fmt %x size %u pts %llu", f.u32Width, f.u32Height, f.u32PicStride[0], f.enImgFormat, f.u32FrameSize, (unsigned long long)f.u64PTS);
	p_AX_IVPS_ReleaseChnFrame(GRP, 0, &f); p_AX_SYS_GetCurPTS(&now);
	return p ? (int)(now - f.u64PTS) : -4;
}

/* Share of the pixels in a box that differ clearly in brightness, every `step`th one looked at; m: a part that does not count (the pointer), or NULL. */
float pic_diff(const uint8_t *a, const uint8_t *b, int x0, int y0, int x1, int y1, int step, int by, const int *m)
{
	int n = 0, k = 0;
	for (int y = y0; y < y1; y += step) {
		const uint8_t *p = a + ((size_t)y * W + x0) * 3, *q = b + ((size_t)y * W + x0) * 3; int skip = m && y >= m[1] && y < m[3];
		for (int x = x0; x < x1; x += step, p += 3 * step, q += 3 * step) {
			int d = (77 * (p[0] - q[0]) + 150 * (p[1] - q[1]) + 29 * (p[2] - q[2])) / 256;
			n++; if ((d > by || d < -by) && !(skip && x >= m[0] && x < m[2])) k++;
		}
	}
	return n ? (float)k / n : 0;
}

#define SEG 32
/* How badly two lines fit; 1 or 2 steps of brightness are only noise. */
static inline unsigned misfit(const uint8_t *p, const uint8_t *q)
{
	uint8x16_t two = vdupq_n_u8(2), a = vabdq_u8(vld1q_u8(p), vld1q_u8(q)), b = vabdq_u8(vld1q_u8(p + 16), vld1q_u8(q + 16));
	uint16x8_t s = vpadalq_u8(vpaddlq_u8(vandq_u8(a, vcgtq_u8(a, two))), vandq_u8(b, vcgtq_u8(b, two))); uint64x2_t t = vpaddlq_u32(vpaddlq_u16(s));
	return vgetq_lane_u64(t, 0) + vgetq_lane_u64(t, 1);
}

/* How far what is in a box has been rolled from picture a to picture b, in pixels: down the page is more than 0 (to the right, when side is set), 0: nothing moved,
 * 99999: something changed, but it was not rolled (or too far to tell). sign: the way we expect, the other one must fit much better to count.
 * part: where the first and the last changed line lie. Every line is looked at as SEG averages; columns that stay as they are belong to a neighbour. */
int pic_shift(const uint8_t *a, const uint8_t *b, int x0, int y0, int x1, int y1, int side, int sign, int *part)
{
	static uint8_t A[W][SEG], B[W][SEG]; static int rich[W + 1];
	int l0 = side ? x0 : y0, n = side ? x1 - x0 : y1 - y0, c0 = side ? y0 : x0, wide = (side ? y1 - y0 : x1 - x0) / SEG, hit[SEG] = { 0 }, first = -1, last = -1;
	part[0] = part[1] = 0; if (n < 40 || wide < 1) return 0;
	for (int i = 0; i < n; i++) for (int s = 0; s < SEG; s++) {
		int p = 0, q = 0, k = 0;
		for (int c = c0 + s * wide; c < c0 + (s + 1) * wide; c += 1 + (wide > 12)) {
			size_t o = side ? ((size_t)c * W + l0 + i) * 3 : ((size_t)(l0 + i) * W + c) * 3; k++;
			p += 77 * a[o] + 150 * a[o + 1] + 29 * a[o + 2]; q += 77 * b[o] + 150 * b[o + 1] + 29 * b[o + 2];
		}
		A[i][s] = p / k >> 8; B[i][s] = q / k >> 8;
	}
	for (int k = 0; k < 2; k++) for (int s = 0; s < SEG; s++) {  /* soften: a sharp screen stops at half a pixel of our picture, and then thin strokes look different */
		uint8_t (*P)[SEG] = k ? B : A; int u = P[0][s];
		for (int i = 0; i < n; i++) { int v = P[i][s], o = i + 1 < n ? P[i + 1][s] : v; P[i][s] = (u + 2 * v + o + 2) >> 2; u = v; }
	}
	for (int i = 0; i < n; i++) {
		int c = 0;
		for (int s = 0; s < SEG; s++) { int d = A[i][s] - B[i][s]; if (d > 5 || d < -5) { hit[s]++; c++; } }
		if (c) { if (first < 0) first = i; last = i; }
	}
	if (first < 0 || last - first < 24) return 0;  /* a blinking caret, a row that lights up under the pointer */
	part[0] = l0 + first; part[1] = l0 + last + 1;
	int m = last + 1 - first;
	for (int s = 0; s < SEG; s++) if (!hit[s]) for (int i = 0; i < n; i++) A[i][s] = B[i][s] = 0;
	for (int edges = 0; edges < 2; edges++) {
		if (edges) for (int k = 0; k < 2; k++) for (int s = 0; s < SEG; s++) {  /* the row under the pointer lights up and stays behind while the list rolls: look only at how each line differs from the one before, a patch of another shade then shows at its two edges only */
			uint8_t (*P)[SEG] = k ? B : A;
			for (int i = n - 1; i >= 0; i--) { int v = 128 + P[i][s] - P[i > 1 ? i - 2 : 0][s]; P[i][s] = v < 0 ? 0 : v > 255 ? 255 : v; }
		}
		long all = 0, still = 0;  /* still: how badly it fits when nothing is moved */
		for (int i = 0; i < m; i++) {  /* how much there is to tell this line by: its difference from the next ones */
			int j = i + 3 < m ? i + 3 : i - 3; if (j < 0) j = i;
			all += rich[i] = misfit(B[first + i], B[first + j]); if (!(i & 1)) still += misfit(A[first + i], B[first + i]);
		}
		float best[2] = { 9, 9 }, miss[2] = { 9, 9 }; int by[2] = { 0, 0 }, most = m - (m / 8 > 32 ? m / 8 : 32);
		for (int d = 1; d < most; d++) for (int w = 0; w < 2; w++) {  /* w 0: b[i] = a[i + d], rolled down */
			long e = 0, r = 0; int i0 = w ? d : 0, i1 = w ? m : m - d;
			for (int i = i0; i < i1; i += 2) r += rich[i], e += misfit(A[first + i + (w ? -d : d)], B[first + i]);
			if (r * 2 < all / 12) continue;  /* only empty space lies over empty space */
			float f = (float)e / r; if (f < best[w]) best[w] = f, by[w] = d, miss[w] = (float)e * m / ((float)(m - d) * (still + 1));
		}
		/* measured on a real page: what is right fits with 0.26 at worst (half a pixel off), what is wrong with 0.48 at best */
		int w = sign < 0 ? 1 : 0; if (best[!w] < best[w] * 0.5f) w = !w;
		if (best[w] < 0.37f || !edges && miss[w] < 0.08f) return w ? -by[w] : by[w];
	}
	return 99999;
}
