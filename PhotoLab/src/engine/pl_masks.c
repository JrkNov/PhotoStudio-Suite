#include "pl_masks.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

static inline float clampf_m(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }
static inline float smoothstep_m(float e0, float e1, float x) {
    if (fabsf(e1 - e0) < 1e-6f) return x >= e1 ? 1.0f : 0.0f;
    float t = clampf_m((x - e0) / (e1 - e0), 0.0f, 1.0f);
    return t * t * (3.0f - 2.0f * t);
}

void pl_mask_init_defaults(PlModuleMask *m) {
    memset(m, 0, sizeof(PlModuleMask));
    m->type = PL_MASK_NONE; m->opacity = 1.0f;
    m->grad_x1 = 0.5f; m->grad_y1 = 0.25f; m->grad_x2 = 0.5f; m->grad_y2 = 0.75f;
    m->rad_cx = 0.5f; m->rad_cy = 0.5f; m->rad_rx = 0.30f; m->rad_ry = 0.30f; m->rad_feather = 0.35f;
    m->brush_hardness = 0.5f; m->path_feather = 0.08f;
    m->luma_min = 0.0f; m->luma_max = 1.0f; m->luma_feather = 0.15f;
    m->hz_center = 210.0f; m->hz_width = 35.0f; m->hz_feather = 0.25f;
}

void pl_rgb_to_jzhz(float r, float g, float b, float *out_jz, float *out_hz_deg) {
    float lr = fmaxf(r, 0.0f), lg = fmaxf(g, 0.0f), lb = fmaxf(b, 0.0f);
    float l = 0.4121656f * lr + 0.5362752f * lg + 0.0514575f * lb;
    float m = 0.2118591f * lr + 0.6807189f * lg + 0.1074065f * lb;
    float s = 0.0883097f * lr + 0.2818474f * lg + 0.6302613f * lb;
    float lp = powf(l / (l + 0.25f), 0.43f), mp = powf(m / (m + 0.25f), 0.43f), sp = powf(s / (s + 0.25f), 0.43f);
    float az = 3.524000f * lp - 4.066708f * mp + 0.542708f * sp;
    float bz = 0.199076f * lp + 1.096799f * mp - 1.295875f * sp;
    *out_jz = clampf_m(0.5f * (lp + mp) * 1.18f, 0.0f, 1.0f);
    float deg = atan2f(bz, az) * (180.0f / 3.14159265f);
    *out_hz_deg = deg < 0.0f ? deg + 360.0f : deg;
}

static float dist_seg_sq(float px, float py, float ax, float ay, float bx, float by) {
    float vx = bx - ax, vy = by - ay, wx = px - ax, wy = py - ay;
    float len2 = vx * vx + vy * vy;
    float t = (len2 > 1e-8f) ? clampf_m((wx * vx + wy * vy) / len2, 0.0f, 1.0f) : 0.0f;
    float dx = px - (ax + t * vx), dy = py - (ay + t * vy);
    return dx * dx + dy * dy;
}

static int build_catmull_rom_path(const PlModuleMask *m, float *sx, float *sy, float *out_minx, float *out_maxx, float *out_miny, float *out_maxy) {
    int cnt = m->path_count > PL_MAX_PATH_PTS ? PL_MAX_PATH_PTS : m->path_count;
    if (cnt < 3) return 0;
    int scnt = 0;
    float minx = 1e9f, maxx = -1e9f, miny = 1e9f, maxy = -1e9f;
    for (int i = 0; i < cnt; i++) {
        int i0 = (i - 1 + cnt) % cnt, i1 = i, i2 = (i + 1) % cnt, i3 = (i + 2) % cnt;
        for (int s = 0; s < 4; s++) {
            float t = (float)s / 4.0f, t2 = t * t, t3 = t2 * t;
            float px = 0.5f * ((2.0f * m->path_x[i1]) + (-m->path_x[i0] + m->path_x[i2]) * t +
                (2.0f * m->path_x[i0] - 5.0f * m->path_x[i1] + 4.0f * m->path_x[i2] - m->path_x[i3]) * t2 +
                (-m->path_x[i0] + 3.0f * m->path_x[i1] - 3.0f * m->path_x[i2] + m->path_x[i3]) * t3);
            float py = 0.5f * ((2.0f * m->path_y[i1]) + (-m->path_y[i0] + m->path_y[i2]) * t +
                (2.0f * m->path_y[i0] - 5.0f * m->path_y[i1] + 4.0f * m->path_y[i2] - m->path_y[i3]) * t2 +
                (-m->path_y[i0] + 3.0f * m->path_y[i1] - 3.0f * m->path_y[i2] + m->path_y[i3]) * t3);
            sx[scnt] = px; sy[scnt] = py;
            if (px < minx) minx = px; if (px > maxx) maxx = px;
            if (py < miny) miny = py; if (py > maxy) maxy = py;
            scnt++;
        }
    }
    *out_minx = minx; *out_maxx = maxx; *out_miny = miny; *out_maxy = maxy;
    return scnt;
}

static float eval_precomputed_path(float nx, float ny, const float *sx, const float *sy, int scnt, float minx, float maxx, float miny, float maxy, float feather) {
    if (scnt < 3) return 0.0f;
    float f = fmaxf(feather, 0.002f);
    if (nx < minx - f || nx > maxx + f || ny < miny - f || ny > maxy + f) return 0.0f;
    bool inside = false;
    float min_d2 = 1e9f;
    for (int i = 0, j = scnt - 1; i < scnt; j = i++) {
        float xi = sx[i], yi = sy[i], xj = sx[j], yj = sy[j];
        if (((yi > ny) != (yj > ny)) && (nx < (xj - xi) * (ny - yi) / (yj - yi + 1e-12f) + xi)) inside = !inside;
        float d2 = dist_seg_sq(nx, ny, xj, yj, xi, yi);
        if (d2 < min_d2) min_d2 = d2;
    }
    if (inside) return 1.0f;
    return 1.0f - smoothstep_m(0.0f, f, sqrtf(min_d2));
}

static float eval_drawn_shape_wh(const PlModuleMask *m, float nx, float ny, float ax, float ay) {
    if (m->type == PL_MASK_GRADIENT) {
        float vx = m->grad_x2 - m->grad_x1, vy = m->grad_y2 - m->grad_y1, len2 = vx * vx + vy * vy;
        return len2 < 1e-6f ? 1.0f : 1.0f - smoothstep_m(0.0f, 1.0f, ((nx - m->grad_x1) * vx + (ny - m->grad_y1) * vy) / len2);
    } else if (m->type == PL_MASK_RADIAL) {
        float dx = (nx - m->rad_cx) * ax, dy = (ny - m->rad_cy) * ay, rad = m->rad_angle * (3.14159265f / 180.0f);
        float ca = cosf(rad), sa = sinf(rad), rx_p = dx * ca + dy * sa, ry_p = -dx * sa + dy * ca;
        float rx = fmaxf(m->rad_rx, 1e-4f), ry = fmaxf(m->rad_ry, 1e-4f);
        float d = sqrtf((rx_p * rx_p) / (rx * rx) + (ry_p * ry_p) / (ry * ry));
        return 1.0f - smoothstep_m(clampf_m(1.0f - m->rad_feather, 0.0f, 0.99f), 1.0f, d);
    } else if (m->type == PL_MASK_BRUSH) {
        int cnt = m->brush_count > PL_MAX_BRUSH_PTS ? PL_MAX_BRUSH_PTS : m->brush_count;
        if (cnt <= 0) return 0.0f;
        float px_s = nx * ax, py_s = ny * ay;
        float best = 0.0f, hard = clampf_m(m->brush_hardness, 0.05f, 0.99f);
        for (int i = 0; i < cnt; i++) {
            if (m->brush_r[i] <= 0.0f) continue;
            float r = fmaxf(m->brush_r[i], 0.002f);
            float x0 = m->brush_x[i] * ax, y0 = m->brush_y[i] * ay, x1 = x0, y1 = y0;
            bool seg = (i > 0 && m->brush_r[i - 1] > 0.0f);
            if (seg) { x0 = m->brush_x[i - 1] * ax; y0 = m->brush_y[i - 1] * ay; }
            float minx = (x0 < x1 ? x0 : x1) - r, maxx = (x0 > x1 ? x0 : x1) + r;
            float miny = (y0 < y1 ? y0 : y1) - r, maxy = (y0 > y1 ? y0 : y1) + r;
            if (px_s < minx || px_s > maxx || py_s < miny || py_s > maxy) continue;
            float d2 = seg ? dist_seg_sq(px_s, py_s, x0, y0, x1, y1) : ((px_s - x1) * (px_s - x1) + (py_s - y1) * (py_s - y1));
            if (d2 < r * r) {
                float val = 1.0f - smoothstep_m(hard * 0.92f, 1.0f, sqrtf(d2) / r);
                if (val > best) best = val;
                if (best >= 0.999f) return 1.0f;
            }
        }
        return best;
    } else if (m->type == PL_MASK_PATH) {
        int cnt = m->path_count > PL_MAX_PATH_PTS ? PL_MAX_PATH_PTS : m->path_count;
        if (cnt < 3) return 0.0f;
        float *sx = (float*)malloc((size_t)(cnt * 4) * sizeof(float));
        float *sy = (float*)malloc((size_t)(cnt * 4) * sizeof(float));
        if (!sx || !sy) { free(sx); free(sy); return 0.0f; }
        float minx, maxx, miny, maxy;
        int scnt = build_catmull_rom_path(m, sx, sy, &minx, &maxx, &miny, &maxy);
        float res = eval_precomputed_path(nx, ny, sx, sy, scnt, minx, maxx, miny, maxy, m->path_feather);
        free(sx); free(sy);
        return res;
    }
    return 1.0f;
}

static inline float fast_pow043(float x) {
    if (x <= 0.0f) return 0.0f;
    float s = sqrtf(x);
    float q = sqrtf(s);
    /* x^0.43 lezi presne mezi x^0.5 (s) a x^0.25 (q) */
    return q * (0.28f + 0.72f * q);
}

static float eval_parametric_jzhz(const PlModuleMask *m, float r, float g, float b) {
    float lr = fmaxf(r, 0.0f), lg = fmaxf(g, 0.0f), lb = fmaxf(b, 0.0f);
    float l = 0.4121656f * lr + 0.5362752f * lg + 0.0514575f * lb;
    float mc = 0.2118591f * lr + 0.6807189f * lg + 0.1074065f * lb;
    float lp = fast_pow043(l / (l + 0.65f)), mp = fast_pow043(mc / (mc + 0.65f));
    float jz = clampf_m(0.5f * (lp + mp) * 1.04f, 0.0f, 1.0f);
    float fj = clampf_m(m->luma_feather, 0.005f, 0.5f);
    float lmin = fminf(m->luma_min, m->luma_max), lmax = fmaxf(m->luma_min, m->luma_max);
    float wj = smoothstep_m(lmin - fj, lmin + fj * 0.2f, jz) * (1.0f - smoothstep_m(lmax - fj * 0.2f, lmax + fj, jz));
    if (!m->hz_enabled || wj <= 0.0001f) return wj;
    float s = 0.0883097f * lr + 0.2818474f * lg + 0.6302613f * lb;
    float sp = fast_pow043(s / (s + 0.25f));
    float az = 3.524000f * lp - 4.066708f * mp + 0.542708f * sp;
    float bz = 0.199076f * lp + 1.096799f * mp - 1.295875f * sp;
    float deg = atan2f(bz, az) * (180.0f / 3.14159265f);
    float hz = deg < 0.0f ? deg + 360.0f : deg;
    float diff = fabsf(hz - m->hz_center); if (diff > 180.0f) diff = 360.0f - diff;
    float hw = fmaxf(m->hz_width, 2.0f), hf = fmaxf(m->hz_feather * 60.0f, 2.0f);
    return wj * (1.0f - smoothstep_m(hw, hw + hf, diff));
}

static float pl_eval_mask_pixel_wh(const PlModuleMask *m, float nx, float ny, float ax, float ay, float r, float g, float b) {
    if (!m) return 1.0f;
    bool hd = (m->type == PL_MASK_GRADIENT || m->type == PL_MASK_RADIAL || m->type == PL_MASK_BRUSH || m->type == PL_MASK_PATH);
    bool hp = (m->param_enabled != 0) || (m->type == PL_MASK_LUMA_RANGE);
    if (!hd && !hp) return 1.0f;
    float wd = hd ? eval_drawn_shape_wh(m, nx, ny, ax, ay) : 1.0f;
    if (hd && hp && m->combine_mode == 0 && wd <= 0.0001f) {
        float w0 = m->inverted ? 1.0f : 0.0f;
        return clampf_m(w0 * clampf_m(m->opacity, 0.0f, 1.0f), 0.0f, 1.0f);
    }
    float wp = hp ? eval_parametric_jzhz(m, r, g, b) : 1.0f;
    float w = (hd && hp) ? (m->combine_mode == 1 ? fmaxf(wd, wp) : (m->combine_mode == 2 ? clampf_m(wd * (1.0f - wp), 0.0f, 1.0f) : wd * wp)) : (hd ? wd : wp);
    if (m->inverted) w = 1.0f - w;
    return clampf_m(w * clampf_m(m->opacity, 0.0f, 1.0f), 0.0f, 1.0f);
}
float pl_eval_mask_pixel(const PlModuleMask *m, float nx, float ny, int w, int h, float r, float g, float b) {
    float ax = (w >= h && h > 0) ? ((float)w / (float)h) : 1.0f;
    float ay = (h > w && w > 0) ? ((float)h / (float)w) : 1.0f;
    return pl_eval_mask_pixel_wh(m, nx, ny, ax, ay, r, g, b);
}

static void box_blur_1ch(float *src, float *tmp, int w, int h, int rad) {
    if (rad < 1) return;
    float inv = 1.0f / (float)(2 * rad + 1);
    #pragma omp parallel for
    for (int y = 0; y < h; y++) {
        float *row = src + (size_t)y * w, *dst = tmp + (size_t)y * w;
        float acc = row[0] * (rad + 1);
        for (int k = 1; k <= rad; k++) acc += row[k < w ? k : w - 1];
        for (int x = 0; x < w; x++) {
            dst[x] = acc * inv;
            int ia = x + rad + 1; if (ia >= w) ia = w - 1;
            int is = x - rad; if (is < 0) is = 0;
            acc += row[ia] - row[is];
        }
    }
    #pragma omp parallel for
    for (int x = 0; x < w; x++) {
        float acc = tmp[x] * (rad + 1);
        for (int k = 1; k <= rad; k++) acc += tmp[(size_t)(k < h ? k : h - 1) * w + x];
        for (int y = 0; y < h; y++) {
            src[(size_t)y * w + x] = acc * inv;
            int ia = y + rad + 1; if (ia >= h) ia = h - 1;
            int is = y - rad; if (is < 0) is = 0;
            acc += tmp[(size_t)ia * w + x] - tmp[(size_t)is * w + x];
        }
    }
}

float* pl_build_blurred_mask(const float *work_rgba, int w, int h, const PlModuleMask *m) {
    return pl_build_blurred_mask_roi(work_rgba, w, h, 0, 0, w, h, m);
}

float* pl_build_blurred_mask_roi(const float *work_rgba, int w, int h, int rx_off, int ry_off, int fw, int fh, const PlModuleMask *m) {
    if (!m || w <= 0 || h <= 0) return NULL;
    if (fw <= 0) fw = w;
    if (fh <= 0) fh = h;
    size_t npix = (size_t)w * (size_t)h;
    float *map = (float*)malloc(npix * sizeof(float));
    if (!map) return NULL;
    float ax = (fw >= fh && fh > 0) ? ((float)fw / (float)fh) : 1.0f;
    float ay = (fh > fw && fw > 0) ? ((float)fh / (float)fw) : 1.0f;
    /* Rychla 32x32 prostorova maska bunek pro stetec (O(1) preskoceni prazdnych oblasti) */
    uint8_t cell_active[1024];
    bool use_grid = (m->type == PL_MASK_BRUSH && m->brush_count > 0);
    if (use_grid) {
        memset(cell_active, 0, sizeof(cell_active));
        int cnt = m->brush_count > PL_MAX_BRUSH_PTS ? PL_MAX_BRUSH_PTS : m->brush_count;
        for (int i = 0; i < cnt; i++) {
            float rx = (fmaxf(m->brush_r[i], 0.002f) * 1.35f) / ax, ry = (fmaxf(m->brush_r[i], 0.002f) * 1.35f) / ay;
            float x0 = m->brush_x[i], y0 = m->brush_y[i], x1 = x0, y1 = y0;
            if (i > 0 && hypotf(x0 - m->brush_x[i - 1], y0 - m->brush_y[i - 1]) < m->brush_r[i] * 5.0f) { x0 = m->brush_x[i - 1]; y0 = m->brush_y[i - 1]; }
            int cx0 = (int)clampf_m(floorf(((x0 < x1 ? x0 : x1) - rx) * 32.0f), 0.0f, 31.0f);
            int cx1 = (int)clampf_m(floorf(((x0 > x1 ? x0 : x1) + rx) * 32.0f), 0.0f, 31.0f);
            int cy0 = (int)clampf_m(floorf(((y0 < y1 ? y0 : y1) - ry) * 32.0f), 0.0f, 31.0f);
            int cy1 = (int)clampf_m(floorf(((y0 > y1 ? y0 : y1) + ry) * 32.0f), 0.0f, 31.0f);
            for (int cy = cy0; cy <= cy1; cy++) for (int cx = cx0; cx <= cx1; cx++) cell_active[cy * 32 + cx] = 1;
        }
    }
    float *path_sx = NULL, *path_sy = NULL;
    int path_scnt = 0;
    float path_minx = 0.0f, path_maxx = 0.0f, path_miny = 0.0f, path_maxy = 0.0f;
    if (m->type == PL_MASK_PATH && m->path_count >= 3) {
        int pcnt = m->path_count > PL_MAX_PATH_PTS ? PL_MAX_PATH_PTS : m->path_count;
        path_sx = (float*)malloc((size_t)(pcnt * 4) * sizeof(float));
        path_sy = (float*)malloc((size_t)(pcnt * 4) * sizeof(float));
        if (path_sx && path_sy) {
            path_scnt = build_catmull_rom_path(m, path_sx, path_sy, &path_minx, &path_maxx, &path_miny, &path_maxy);
        }
    }
    bool fast_sub2 = (npix > 250000ULL && (m->param_enabled != 0 || m->type == PL_MASK_LUMA_RANGE || m->type == PL_MASK_BRUSH));
    if (fast_sub2) {
        int hw = (w + 1) / 2, hh = (h + 1) / 2;
        #pragma omp parallel for collapse(2)
        for (int hy = 0; hy < hh; hy++) {
            for (int hx = 0; hx < hw; hx++) {
                int x = hx * 2, y = hy * 2;
                size_t i = (size_t)y * w + x;
                float nx = (float)(rx_off + x) / (float)fw, ny = (float)(ry_off + y) / (float)fh;
                float val = 0.0f;
                if (use_grid && m->param_enabled == 0 && !m->inverted) {
                    int gx = (int)(nx * 31.99f), gy = (int)(ny * 31.99f);
                    if (gx >= 0 && gx < 32 && gy >= 0 && gy < 32 && !cell_active[gy * 32 + gx]) {
                        map[i] = 0.0f;
                        if (x + 1 < w) map[i + 1] = 0.0f;
                        if (y + 1 < h) { map[i + w] = 0.0f; if (x + 1 < w) map[i + w + 1] = 0.0f; }
                        continue;
                    }
                }
                float r0 = work_rgba ? work_rgba[i * 4 + 0] : 0.0f;
                float g0 = work_rgba ? work_rgba[i * 4 + 1] : 0.0f;
                float b0 = work_rgba ? work_rgba[i * 4 + 2] : 0.0f;
                if (m->type == PL_MASK_PATH && path_scnt >= 3) {
                    float wd = eval_precomputed_path(nx, ny, path_sx, path_sy, path_scnt, path_minx, path_maxx, path_miny, path_maxy, m->path_feather);
                    float wp = (m->param_enabled != 0) ? eval_parametric_jzhz(m, r0, g0, b0) : 1.0f;
                    float wv = (m->param_enabled != 0) ? ((m->combine_mode == 1) ? fmaxf(wd, wp) : ((m->combine_mode == 2) ? clampf_m(wd * (1.0f - wp), 0.0f, 1.0f) : wd * wp)) : wd;
                    if (m->inverted) wv = 1.0f - wv;
                    val = clampf_m(wv * clampf_m(m->opacity, 0.0f, 1.0f), 0.0f, 1.0f);
                } else {
                    val = pl_eval_mask_pixel_wh(m, nx, ny, ax, ay, r0, g0, b0);
                }
                map[i] = val;
                if (x + 1 < w) map[i + 1] = val;
                if (y + 1 < h) {
                    map[i + w] = val;
                    if (x + 1 < w) map[i + w + 1] = val;
                }
            }
        }
    } else {
    #pragma omp parallel for
    for (size_t i = 0; i < npix; i++) {
        int x = (int)(i % w), y = (int)(i / w);
        float nx = (float)(rx_off + x) / (float)fw, ny = (float)(ry_off + y) / (float)fh;
        if (use_grid && m->param_enabled == 0 && !m->inverted) {
            int gx = (int)(nx * 31.99f), gy = (int)(ny * 31.99f);
            if (!cell_active[gy * 32 + gx]) { map[i] = 0.0f; continue; }
        }
        float r0 = work_rgba ? work_rgba[i * 4 + 0] : 0.0f;
        float g0 = work_rgba ? work_rgba[i * 4 + 1] : 0.0f;
        float b0 = work_rgba ? work_rgba[i * 4 + 2] : 0.0f;
        if (m->type == PL_MASK_PATH && path_scnt >= 3) {
            float wd = eval_precomputed_path(nx, ny, path_sx, path_sy, path_scnt, path_minx, path_maxx, path_miny, path_maxy, m->path_feather);
            bool hp = (m->param_enabled != 0);
            float wp = hp ? eval_parametric_jzhz(m, r0, g0, b0) : 1.0f;
            float wv = hp ? (m->combine_mode == 1 ? fmaxf(wd, wp) : (m->combine_mode == 2 ? clampf_m(wd * (1.0f - wp), 0.0f, 1.0f) : wd * wp)) : wd;
            if (m->inverted) wv = 1.0f - wv;
            map[i] = clampf_m(wv * clampf_m(m->opacity, 0.0f, 1.0f), 0.0f, 1.0f);
        } else {
            map[i] = pl_eval_mask_pixel_wh(m, nx, ny, ax, ay, r0, g0, b0);
        }
    }
    }
    free(path_sx);
    free(path_sy);
    bool has_param = (m->param_enabled != 0) || (m->type == PL_MASK_LUMA_RANGE);
    float eff_blur = m->mask_blur;
    if ((has_param || m->type == PL_MASK_BRUSH) && eff_blur < 2.2f) eff_blur = 2.2f;
    if (eff_blur > 0.5f) {
        int dw = w / 2, dh = h / 2;
        if (dw > 32 && dh > 32) {
            float *small = (float*)malloc((size_t)dw * dh * sizeof(float));
            float *tmp = (float*)malloc((size_t)dw * dh * sizeof(float));
            if (small && tmp) {
                for (int y = 0; y < dh; y++) for (int x = 0; x < dw; x++) small[y * dw + x] = map[(y * 2) * w + (x * 2)];
                int rad = (int)clampf_m(eff_blur * ((float)dw / 700.0f), 1.0f, 60.0f);
                box_blur_1ch(small, tmp, dw, dh, rad);
                #pragma omp parallel for
                for (int y = 0; y < h; y++) {
                    int sy = (y / 2) < dh ? (y / 2) : (dh - 1);
                    for (int x = 0; x < w; x++) {
                        int sx = (x / 2) < dw ? (x / 2) : (dw - 1);
                        map[(size_t)y * w + x] = small[(size_t)sy * dw + sx];
                    }
                }
            }
            free(small); free(tmp);
        }
    }
    return map;
}

void pl_overlay_mask_bgra(uint8_t *bgra, const float *work_rgba, int w, int h, const PlModuleMask *m) {
    pl_overlay_mask_bgra_crop(bgra, work_rgba, w, h, 0.0f, 0.0f, 1.0f, 1.0f, w, h, m);
}
void pl_overlay_mask_bgra_crop(uint8_t *bgra, const float *work_rgba, int w, int h, float cx0, float cy0, float cw, float ch, int fw, int fh, const PlModuleMask *m) {
    float *map = pl_build_blurred_mask_roi(work_rgba, w, h, (int)roundf(cx0 * fw), (int)roundf(cy0 * fh), fw, fh, m);
    if (!map) return;
    size_t npix = (size_t)w * (size_t)h;
    #pragma omp parallel for
    for (size_t i = 0; i < npix; i++) {
        float a = (*(map + i)) * 0.60f;
        if (a > 0.01f) {
            uint8_t *p = bgra + i * 4;
            *(p + 0) = (uint8_t)((*(p + 0)) * (1.0f - a) + 25.0f * a);
            *(p + 1) = (uint8_t)((*(p + 1)) * (1.0f - a) + 215.0f * a);
            *(p + 2) = (uint8_t)((*(p + 2)) * (1.0f - a) + 255.0f * a);
        }
    }
    free(map);
}

void pl_mask_add_brush_pt(PlModuleMask *m, float nx, float ny, float r) {
    if (!m || m->brush_count >= PL_MAX_BRUSH_PTS) return;
    int i = m->brush_count++;
    m->brush_x[i] = nx; m->brush_y[i] = ny; m->brush_r[i] = r;
}
void pl_mask_clear_brush(PlModuleMask *m) { if (m) m->brush_count = 0; }
void pl_mask_add_path_pt(PlModuleMask *m, float nx, float ny) {
    if (!m || m->path_count >= PL_MAX_PATH_PTS) return;
    int i = m->path_count++;
    m->path_x[i] = nx; m->path_y[i] = ny;
}
void pl_mask_clear_path(PlModuleMask *m) { if (m) m->path_count = 0; }
void pl_overlay_mask_rgba_to_bgra(uint8_t *bgra, const float *rgba, int w, int h, const PlModuleMask *m) {
    pl_overlay_mask_bgra(bgra, rgba, w, h, m);
}


void pl_blur_mask_map(float *map, int w, int h, float mask_blur, int ref_w, int ref_h) {
    if (!map || w <= 1 || h <= 1 || mask_blur <= 0.01f) return;
    int ref_edge = (ref_w > ref_h) ? ref_w : ref_h;
    if (ref_edge < 64) ref_edge = (w > h) ? w : h;
    int rad = (int)roundf(mask_blur * ((float)ref_edge / 1200.0f));
    if (rad < 1) rad = 1;
    if (rad > 180) rad = 180;

    size_t n = (size_t)w * (size_t)h;
    float *tmp = (float*)malloc(n * sizeof(float));
    float *orig = (float*)malloc(n * sizeof(float));
    if (!tmp || !orig) { free(tmp); free(orig); return; }
    memcpy(orig, map, n * sizeof(float));

    for (int pass = 0; pass < 2; pass++) {
        #pragma omp parallel for
        for (int y = 0; y < h; y++) {
            float *row = map + (size_t)y * w;
            float *dst = tmp + (size_t)y * w;
            double acc = 0.0;
            for (int x = -rad; x <= rad; x++) {
                int cx = x < 0 ? 0 : (x >= w ? w - 1 : x);
                acc += row[cx];
            }
            double inv = 1.0 / (double)(2 * rad + 1);
            for (int x = 0; x < w; x++) {
                dst[x] = (float)(acc * inv);
                int x_rem = x - rad; if (x_rem < 0) x_rem = 0;
                int x_add = x + rad + 1; if (x_add >= w) x_add = w - 1;
                acc += (double)row[x_add] - (double)row[x_rem];
            }
        }
        #pragma omp parallel for
        for (int x = 0; x < w; x++) {
            double acc = 0.0;
            for (int y = -rad; y <= rad; y++) {
                int cy = y < 0 ? 0 : (y >= h ? h - 1 : y);
                acc += tmp[(size_t)cy * w + x];
            }
            double inv = 1.0 / (double)(2 * rad + 1);
            for (int y = 0; y < h; y++) {
                map[(size_t)y * w + x] = (float)(acc * inv);
                int y_rem = y - rad; if (y_rem < 0) y_rem = 0;
                int y_add = y + rad + 1; if (y_add >= h) y_add = h - 1;
                acc += (double)tmp[(size_t)y_add * w + x] - (double)tmp[(size_t)y_rem * w + x];
            }
        }
    }

    float max_orig = 0.0f, max_blur = 0.0f;
    for (size_t i = 0; i < n; i++) {
        if (orig[i] > max_orig) max_orig = orig[i];
        if (orig[i] > 0.25f && map[i] > max_blur) max_blur = map[i];
    }
    if (max_orig > 0.1f && max_blur > 0.02f && max_blur < max_orig * 0.96f) {
        float gain = max_orig / max_blur;
        if (gain > 8.0f) gain = 8.0f;
        #pragma omp parallel for
        for (size_t i = 0; i < n; i++) {
            float v = map[i] * gain;
            map[i] = (v > 1.0f) ? 1.0f : ((v < 0.0f) ? 0.0f : v);
        }
    }
    free(tmp);
    free(orig);
}
