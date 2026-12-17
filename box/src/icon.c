/* Looks for a small picture (an icon) in the picture of the screen, wherever it stands now. Brightness only, and measured against its own surroundings, so that a paler
 * or darker copy still fits. A few pairs of points (bright against dark) throw out nearly every place at once, the rest is compared in full. */
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#define W 1920
#define H 1080
#define MOST 64
#define PAIRS 10
struct hit { int x, y; float fit; };

/* Brightness of a part of the picture, softened a little: a sharp screen stops at half a pixel of ours. */
void icon_grey(const uint8_t *rgb, int x0, int y0, int w, int h, uint8_t *out)
{
	static uint8_t row[3][W];
	for (int y = -1; y <= h; y++) {
		int sy = y0 + y; sy = sy < 0 ? 0 : sy >= H ? H - 1 : sy;
		const uint8_t *p = rgb + ((size_t)sy * W + x0) * 3; uint8_t *r = row[(y + 3) % 3];
		for (int x = 0; x < w; x++, p += 3) r[x] = (77 * p[0] + 150 * p[1] + 29 * p[2]) >> 8;
		if (y < 1) continue;
		const uint8_t *a = row[(y + 1) % 3], *b = row[(y + 2) % 3], *c = r; uint8_t *o = out + (size_t)(y - 1) * w;
		o[0] = b[0]; o[w - 1] = b[w - 1];
		for (int x = 1; x < w - 1; x++) o[x] = (a[x] + c[x] + b[x - 1] + b[x + 1] + 4 * b[x] + 4) >> 3;
	}
}

/* t: the small picture, tw x th, already soft. The best places (its upper left corner), best first, no two closer than half its size. */
int icon_find(const uint8_t *rgb, int x0, int y0, int x1, int y1, const uint8_t *t, int tw, int th, float least, struct hit *out)
{
	static uint8_t g[W * H]; int w = x1 - x0, h = y1 - y0, n = tw * th, found = 0, hi[PAIRS], lo[PAIRS], need[PAIRS], np = 0;
	if (w < tw || h < th || n < 64) return 0;
	icon_grey(rgb, x0, y0, w, h, g);
	long s = 0, q = 0; for (int i = 0; i < n; i++) s += t[i], q += t[i] * t[i];
	double var = q - (double)s * s / n; if (var < 40.0 * n) return 0;	/* nothing to tell it by */
	static uint8_t used[4096]; for (int i = 0; i < n; i++) used[i] = 0;
	while (np < PAIRS) {	/* the strongest ones, spread out */
		int a = -1, b = -1;
		for (int i = 0; i < n; i++) if (!used[i]) { if (a < 0 || t[i] > t[a]) a = i; if (b < 0 || t[i] < t[b]) b = i; }
		if (a < 0 || t[a] - t[b] < 24) break;
		hi[np] = a / tw * w + a % tw; lo[np] = b / tw * w + b % tw; need[np] = (t[a] - t[b]) * 3 / 10; np++;
		int m[2] = { a, b };
		for (int k = 0; k < 2; k++) for (int dy = -2; dy <= 2; dy++) for (int dx = -2; dx <= 2; dx++) { int X = m[k] % tw + dx, Y = m[k] / tw + dy; if (X >= 0 && Y >= 0 && X < tw && Y < th) used[Y * tw + X] = 1; }
	}
	for (int y = 0; y + th <= h; y++) for (int x = 0; x + tw <= w; x++) {
		const uint8_t *p = g + (size_t)y * w + x; int bad = 0;
		for (int k = 0; k < np && bad < 3; k++) bad += p[hi[k]] - p[lo[k]] < need[k];
		if (bad >= 3) continue;
		uint32_t S = 0, Q = 0, C = 0;
		for (int j = 0; j < th; j++) { const uint8_t *a = p + (size_t)j * w, *b = t + j * tw; for (int i = 0; i < tw; i++) S += a[i], Q += a[i] * a[i], C += a[i] * b[i]; }
		double v = Q - (double)S * S / n; if (v < 0.04 * var) continue;
		float f = (C - (double)S * s / n) / sqrt(v * var); if (f < least) continue;
		int k; for (k = 0; k < found; k++) if (abs(out[k].x - x - x0) * 2 < tw && abs(out[k].y - y - y0) * 2 < th) break;
		if (k < found) { if (out[k].fit < f) out[k] = (struct hit){ x + x0, y + y0, f }; }
		else if (found < MOST) out[found++] = (struct hit){ x + x0, y + y0, f };
		else { int l = 0; for (k = 1; k < found; k++) if (out[k].fit < out[l].fit) l = k; if (out[l].fit < f) out[l] = (struct hit){ x + x0, y + y0, f }; }
	}
	for (int i = 1; i < found; i++) { struct hit a = out[i]; int k = i; for (; k && out[k - 1].fit < a.fit; k--) out[k] = out[k - 1]; out[k] = a; }
	return found;
}

/* What stands next to the thing at x, y: single drawings in the same row and in the same column, the four nearest on each side, each of them closed off by emptiness all round.
 * Every two numbers of out are the middle of one. Outlines only, so a coloured ground or a bar behind it does not matter. */
int icon_near(const uint8_t *rgb, int x0, int y0, int x1, int y1, int x, int y, int far, int *out)
{
	enum { HALF = 17, GAP = 5 }; int n = 0;
	for (int up = 0; up < 2; up++) {
		int a0 = (up ? y : x) - far, a1 = (up ? y : x) + far, b0 = (up ? x : y) - HALF, b1 = (up ? x : y) + HALF, lo = up ? y0 : x0, hi = up ? y1 : x1;
		if (a0 < lo) a0 = lo;
		if (a1 > hi) a1 = hi;
		if (b0 < (up ? x0 : y0) || b1 + 1 >= (up ? x1 : y1) || a1 - a0 < 12) continue;
		static uint8_t g[W * (2 * HALF + 2)]; static uint64_t ink[W]; int len = a1 - a0, wide = 2 * HALF + 1;
		for (int i = 0; i < len; i++) for (int j = 0; j <= wide; j++) { const uint8_t *p = rgb + ((size_t)(up ? a0 + i : b0 + j) * W + (up ? b0 + j : a0 + i)) * 3; g[i * (wide + 1) + j] = (77 * p[0] + 150 * p[1] + 29 * p[2]) >> 8; }
		for (int i = 0; i < len; i++) { ink[i] = 0; if (i + 1 < len) for (int j = 0; j < wide; j++) { int v = g[i * (wide + 1) + j]; if (abs(v - g[(i + 1) * (wide + 1) + j]) > 22 || abs(v - g[i * (wide + 1) + j + 1]) > 22) ink[i] |= 1ull << j; } }
		int at[64][3], k = 0, from = -1, last = -1; uint64_t all = 0;
		for (int i = 0; i <= len && k < 64; i++) {
			int on = i < len && ink[i]; if (on) { if (from < 0) from = i; last = i; all |= ink[i]; }
			if (from < 0 || (i < len && i - last < GAP)) continue;
			int t = 0, b = wide - 1, w = last - from + 1; while (!(all >> t & 1)) t++; while (!(all >> b & 1)) b--;
			int whole = from > 1 && last < len - 2 && t > 0 && b < wide - 1, h = b - t + 1;
			if (whole && w >= 6 && w <= 40 && h >= 6) { at[k][0] = a0 + (from + last + 1) / 2; at[k][1] = b0 + (t + b + 1) / 2; at[k++][2] = a0 + last < (up ? y : x) - 6 ? -1 : a0 + from > (up ? y : x) + 6 ? 1 : 0; }
			from = -1; all = 0;
		}
		for (int i = k - 1, m = 0; i >= 0 && m < 4; i--) if (at[i][2] < 0) { out[2 * n] = up ? at[i][1] : at[i][0]; out[2 * n++ + 1] = up ? at[i][0] : at[i][1]; m++; }
		for (int i = 0, m = 0; i < k && m < 4; i++) if (at[i][2] > 0) { out[2 * n] = up ? at[i][1] : at[i][0]; out[2 * n++ + 1] = up ? at[i][0] : at[i][1]; m++; }
	}
	return n;
}
