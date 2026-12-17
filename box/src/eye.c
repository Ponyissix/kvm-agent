/* Reads the text on a screen with Baidu's PP-OCRv6 small (fixed-size models: finder 960x960, reader 48x320).
 * The screen is scaled to 3/4 and searched in tiles; long lines are read in overlapping pieces, short ones share a run;
 * a tile or a line whose pixels were seen before is not worked on again. The models run through `run`: on the box the NPU (axnpu.c),
 * in the test on the Mac the same models in onnxruntime. Not thread-safe: one call at a time. */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define DW 960
#define RW 320
#define RH 48
#define STEPS 40
#define GAP 32
#define MAXB 1500
#define MAXP 4000
#define CACHE 4096
#define TILES 16
#define TEXT 512

typedef int (*run_fn)(int which, const float **in, float **out);	/* 0: finder, 1: reader; first call with *in == NULL gives the buffers */
struct line { int x, y, w, h; float sure; char text[TEXT]; };
struct box { int x0, y0, x1, y1; };
struct piece { int b, i, x, w, r, from, to, at, run; };	/* pixels x..x+w of box b; r wide when scaled; steps from..to of it count */
struct seen { uint64_t key; float sure; char text[TEXT - 8]; };

static run_fn run;
int eye_raw;	/* 1: the models take 0..255 and normalise themselves (the box's do), 0: like the original ones */
static float *din, *dout, *rin, *rout;
static char **keys, *keytext;
static int nkeys, classes;
static struct seen *cache, *now;	/* lines of earlier pictures; lines of this one */
static uint64_t tkey[TILES];
static uint8_t *tmap[TILES];
static uint8_t *map, *small;
static int *stack, mapsize;
int eye_tiles, eye_runs, eye_lines;	/* what the last call really had to do */

static uint64_t hash(const uint8_t *p, int n, uint64_t h)
{
	uint64_t v;
	for (; n >= 8; n -= 8, p += 8) { memcpy(&v, p, 8); h = (h ^ v) * 0x9E3779B97F4A7C15ull; h ^= h >> 29; }
	for (; n > 0; n--) h = (h ^ *p++) * 0x100000001B3ull;
	return h;
}

int eye_load(run_fn fn, const char *dict, int size, int nclasses)
{
	int i, n = 1;
	const float *a = NULL; float *b = NULL;

	run = fn; classes = nclasses;
	if (run(0, &a, &b)) return -1;
	din = (float *)a; dout = b; a = NULL; b = NULL;
	if (run(1, &a, &b)) return -2;
	rin = (float *)a; rout = b;
	keytext = malloc(size + 1); memcpy(keytext, dict, size); keytext[size] = 0;
	for (i = 0; i < size; i++) n += keytext[i] == '\n';
	keys = calloc(n + 3, sizeof(*keys)); nkeys = 0; keys[nkeys++] = "";
	for (char *s = keytext, *e; s && *s; s = e) {
		e = strchr(s, '\n'); if (e) *e++ = 0;
		i = strlen(s); if (i && s[i - 1] == '\r') s[i - 1] = 0;
		keys[nkeys++] = s;
	}
	keys[nkeys++] = " ";
	cache = calloc(CACHE, sizeof(*cache)); now = calloc(MAXB, sizeof(*now));
	return nkeys == classes ? 0 : nkeys;
}

/* 3/4 of the size, every pixel the mean of the area it covers (weights in quarters of the source pixel). */
static void shrink(const uint8_t *rgb, int stride, int w, int h, uint8_t *out, int ow, int oh)
{
	static const int W[3][2] = { { 3, 1 }, { 2, 2 }, { 1, 3 } };
	for (int y = 0; y < oh; y++) {
		int sy = y / 3 * 4 + y % 3, wy0 = W[y % 3][0], wy1 = W[y % 3][1];
		const uint8_t *a = rgb + (size_t)(sy < h ? sy : h - 1) * stride, *b = rgb + (size_t)(sy + 1 < h ? sy + 1 : h - 1) * stride;
		uint8_t *d = out + (size_t)y * ow * 3;
		for (int x = 0; x < ow; x++, d += 3) {
			int sx = x / 3 * 4 + x % 3, x0 = (sx < w ? sx : w - 1) * 3, x1 = (sx + 1 < w ? sx + 1 : w - 1) * 3, wx0 = W[x % 3][0], wx1 = W[x % 3][1];
			for (int c = 0; c < 3; c++)
				d[c] = (wy0 * (wx0 * a[x0 + c] + wx1 * a[x1 + c]) + wy1 * (wx0 * b[x0 + c] + wx1 * b[x1 + c]) + 8) >> 4;
		}
	}
}

static int cuts(int L, int *at)
{
	int n = 1, i;
	at[0] = 0;
	if (L <= DW) return 1;
	n = (L - 64 + DW - 64 - 1) / (DW - 64);
	for (i = 0; i < n; i++) at[i] = (int)((long)i * (L - DW) / (n - 1));
	return n;
}

/* Where text stands: boxes in pixels of the picture. */
static int find(const uint8_t *rgb, int stride, int w, int h, struct box *B)
{
	static const float mean[3] = { 103.53f, 116.28f, 123.675f }, std[3] = { 57.375f, 57.12f, 58.395f };	/* r, g, b: the model takes BGR with ImageNet's order */
	int sw = (w * 3 + 3) / 4, sh = (h * 3 + 3) / 4, xs[8], ys[8], nx = cuts(sw, xs), ny = cuts(sh, ys), n = 0, t = 0;

	if (sw * sh > mapsize) { mapsize = sw * sh; map = realloc(map, mapsize); small = realloc(small, mapsize * 3); stack = realloc(stack, mapsize * sizeof(int)); }
	shrink(rgb, stride, w, h, small, sw, sh);
	memset(map, 0, (size_t)sw * sh);
	for (int j = 0; j < ny; j++)
		for (int i = 0; i < nx; i++, t++) {
			int tw = sw - xs[i] < DW ? sw - xs[i] : DW, th = sh - ys[j] < DW ? sh - ys[j] : DW;
			uint64_t k = hash((uint8_t *)(int[]){ tw, th }, 8, 7);
			for (int y = 0; y < th; y++) k = hash(small + ((size_t)(ys[j] + y) * sw + xs[i]) * 3, tw * 3, k);
			if (t >= TILES) return -1;
			if (!tmap[t] || tkey[t] != k) {
				if (!tmap[t]) tmap[t] = malloc(DW * DW);
				for (int c = 0; c < 3; c++) {	/* plane c of the input is B, G, R */
					float *p = din + (size_t)c * DW * DW, lut[256], z;
					for (int v = 0; v < 256; v++) lut[v] = eye_raw ? v : (v - mean[2 - c]) / std[2 - c];
					z = lut[0];
					for (int y = 0; y < DW; y++) {
						const uint8_t *s = small + ((size_t)(ys[j] + y) * sw + xs[i]) * 3 + (2 - c);
						int x = 0;
						if (y < th) for (; x < tw; x++, s += 3) p[(size_t)y * DW + x] = lut[*s];
						for (; x < DW; x++) p[(size_t)y * DW + x] = z;
					}
				}
				{ const float *a = din; float *b = dout; if (run(0, &a, &b)) return -1; }
				for (int q = 0; q < DW * DW; q++) { float v = dout[q]; tmap[t][q] = v <= 0 ? 0 : v >= 1 ? 255 : (uint8_t)(v * 255); }
				tkey[t] = k; eye_tiles++;
			}
			for (int y = 0; y < th; y++) {
				uint8_t *d = map + (size_t)(ys[j] + y) * sw + xs[i], *s = tmap[t] + (size_t)y * DW;
				for (int x = 0; x < tw; x++) if (s[x] > d[x]) d[x] = s[x];
			}
		}
	for (int i = 0; i < sw * sh && n < MAXB; i++) {
		int top = 0, x0 = sw, y0 = sh, x1 = -1, y1 = -1, count = 0; long sum = 0;
		if (map[i] <= 76) continue;
		stack[top++] = i; sum += map[i]; map[i] = 0;	/* taken out of the map as it is visited */
		while (top) {
			int p = stack[--top], px = p % sw, py = p / sw;
			count++;
			if (px < x0) x0 = px;
			if (px > x1) x1 = px;
			if (py < y0) y0 = py;
			if (py > y1) y1 = py;
			for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
				int qx = px + dx, qy = py + dy, q = qy * sw + qx;
				if (qx < 0 || qy < 0 || qx >= sw || qy >= sh || map[q] <= 76) continue;
				sum += map[q]; map[q] = 0; stack[top++] = q;
			}
		}
		int bw = x1 - x0 + 1, bh = y1 - y0 + 1; float d = bw * bh * 1.6f / (2 * (bw + bh));
		if (bw < 4 || bh < 3 || sum < 127L * count) continue;
		struct box b = { (int)fmaxf(0, (x0 - d) / .75f), (int)fmaxf(0, (y0 - d) / .75f), (int)ceilf((x1 + 1 + d) / .75f), (int)ceilf((y1 + 1 + d) / .75f) };
		if (b.x1 > w) b.x1 = w;
		if (b.y1 > h) b.y1 = h;
		if (b.x1 - b.x0 > 3 && b.y1 - b.y0 > 3) B[n++] = b;
	}
	return n;
}

/* Part of a line into the reader's input at column `at`: bilinear, BGR, -1..1. */
static void put(const uint8_t *rgb, int stride, int w, int h, int r, int at)
{
	float sx = (float)w / r, sy = (float)h / RH;
	static int xa[RW], xb[RW]; static float fx[RW];

	for (int x = 0; x < r; x++) { float f = (x + .5f) * sx - .5f; int i = (int)floorf(f); fx[x] = f - i; xa[x] = (i < 0 ? 0 : i >= w ? w - 1 : i) * 3; xb[x] = (i + 1 >= w ? w - 1 : i + 1 < 0 ? 0 : i + 1) * 3; }
	for (int y = 0; y < RH; y++) {
		float f = (y + .5f) * sy - .5f; int i = (int)floorf(f); float wy = f - i;
		const uint8_t *a = rgb + (size_t)(i < 0 ? 0 : i >= h ? h - 1 : i) * stride, *b = rgb + (size_t)(i + 1 >= h ? h - 1 : i + 1) * stride;
		for (int c = 0; c < 3; c++) {
			float *d = rin + ((size_t)c * RH + y) * RW + at; int o = 2 - c;
			for (int x = 0; x < r; x++) {
				float t = a[xa[x] + o] + (a[xb[x] + o] - a[xa[x] + o]) * fx[x], u = b[xa[x] + o] + (b[xb[x] + o] - b[xa[x] + o]) * fx[x];
				d[x] = eye_raw ? t + (u - t) * wy : (t + (u - t) * wy) / 127.5f - 1;
			}
		}
	}
}

static int wider(const void *a, const void *b) { return ((const struct piece *)b)->r - ((const struct piece *)a)->r; }
static int inorder(const void *a, const void *b) { const struct piece *p = a, *q = b; return p->b != q->b ? p->b - q->b : p->i - q->i; }

/* The text inside x0,y0..x1,y1 of an RGB picture; places in pixels of the whole picture. */
int eye_read(const uint8_t *pic, int width, int x0, int y0, int x1, int y1, struct line *out, int max)
{
	static struct box B[MAXB]; static struct piece P[MAXP]; static int used[MAXP]; static int16_t (*best)[STEPS]; static float (*conf)[STEPS];
	int stride = width * 3, np = 0, nr = 0, n, m = 0; const uint8_t *rgb = pic + ((size_t)y0 * width + x0) * 3;

	eye_tiles = eye_runs = eye_lines = 0;
	n = find(rgb, stride, x1 - x0, y1 - y0, B);
	if (n < 0) return n;
	for (int b = 0; b < n; b++) {
		int w = B[b].x1 - B[b].x0, h = B[b].y1 - B[b].y0, full = (RW * h + RH - 1) / RH, step = full - h; float k = (float)RH / h;
		uint64_t q = hash((uint8_t *)(int[]){ w, h }, 8, 3);
		for (int y = B[b].y0; y < B[b].y1; y++) q = hash(rgb + (size_t)y * stride + B[b].x0 * 3, w * 3, q);
		q |= 1;
		if (cache[q % CACHE].key == q) { now[b] = cache[q % CACHE]; continue; }
		now[b] = (struct seen){ .key = q };
		eye_lines++;
		for (int x = 0, i = 0; np < MAXP; x += step, i++) {
			int last = w <= full || x + step >= w - h; struct piece *p = &P[np++];
			p->b = b; p->i = i; p->x = x; p->w = w - x < full ? w - x : full; p->r = (int)ceilf(k * p->w); if (p->r > RW) p->r = RW;
			p->from = i ? (int)lroundf(h / 2.f * k / 8) : 0; p->to = last ? (p->r + 7) / 8 : (int)lroundf((step + h / 2.f) * k / 8);
			if (last) break;
		}
	}
	qsort(P, np, sizeof(*P), wider);
	for (int i = 0; i < np; i++) {	/* first run with room */
		int r;
		for (r = 0; r < nr; r++) { int at = (used[r] + GAP + 7) / 8 * 8; if (at + P[i].r <= RW) { P[i].at = at; break; } }
		if (r == nr) { nr++; P[i].at = 0; }
		P[i].run = r; used[r] = P[i].at + P[i].r;
	}
	if (nr) { best = realloc(best, nr * sizeof(*best)); conf = realloc(conf, nr * sizeof(*conf)); }
	for (int r = 0; r < nr; r++) {
		const float *a = rin; float *b = rout;
		for (int i = 0; i < RW * RH * 3; i++) rin[i] = eye_raw ? 127.5f : 0;
		for (int i = 0; i < np; i++) if (P[i].run == r) { struct box *q = &B[P[i].b]; put(rgb + (size_t)q->y0 * stride + (q->x0 + P[i].x) * 3, stride, P[i].w, q->y1 - q->y0, P[i].r, P[i].at); }
		if (run(1, &a, &b)) return -1;
		eye_runs++;
		for (int t = 0; t < STEPS; t++) { const float *p = rout + (size_t)t * classes; int k = 0; float v = p[0]; for (int c = 1; c < classes; c++) if (p[c] > v) { v = p[c]; k = c; } best[r][t] = k; conf[r][t] = v; }
	}
	qsort(P, np, sizeof(*P), inorder);
	for (int i = 0; i < np; ) {
		int b = P[i].b, last = 0, chars = 0; float sum = 0; struct seen *s = &now[b]; size_t len = 0;
		for (; i < np && P[i].b == b; i++)
			for (int t = P[i].from; t < P[i].to; t++) {
				int o = P[i].at / 8 + t, c; if (o >= STEPS) break;
				c = (uint16_t)best[P[i].run][o];
				if (c && c != last && c < nkeys) { size_t l = strlen(keys[c]); if (len + l + 1 < sizeof(s->text)) { memcpy(s->text + len, keys[c], l + 1); len += l; } sum += conf[P[i].run][o]; chars++; }
				last = c;
			}
		s->sure = chars ? sum / chars : 0; cache[s->key % CACHE] = *s;
	}
	for (int b = 0; b < n && m < max; b++) {
		struct seen *s = &now[b]; char *a = s->text; size_t l;
		if (s->sure <= .5f) continue;
		while (*a == ' ') a++;
		l = strlen(a); while (l && a[l - 1] == ' ') l--;
		if (!l) continue;
		out[m] = (struct line){ x0 + B[b].x0, y0 + B[b].y0, B[b].x1 - B[b].x0, B[b].y1 - B[b].y0, s->sure, "" }; memcpy(out[m].text, a, l); out[m].text[l] = 0; m++;
	}
	return m;
}
