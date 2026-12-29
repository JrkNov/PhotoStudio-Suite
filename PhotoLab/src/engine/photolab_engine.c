#include <signal.h>
#include <execinfo.h>
#include <malloc.h>
#include <stddef.h>
#include "pl_onnx.h"
static void build_ai_profile_path(const char *make, const char *model, char *out_onnx, size_t max_len);
#include <unistd.h>
#include "pl_masks.h"
#include "pl_opencl.h"
#include "photolab_engine.h"
#include <stdlib.h>
static size_t g_pl_cache_max_pixels = 65000000ULL;
void pl_set_cache_max_mpix(int mpix) { if (mpix < 8) mpix = 8; if (mpix > 100) mpix = 100; g_pl_cache_max_pixels = (size_t)mpix * 1000000ULL; }
#include <string.h>
#include <stdio.h>
#include <math.h>
#include "pl_math_shared.h"
#include <ctype.h>
#include <libraw/libraw.h>
#include <lensfun/lensfun.h>
#include <pthread.h>
#include <gdk-pixbuf/gdk-pixbuf.h>
#ifdef _OPENMP
#include <omp.h>
#endif

struct PlImageBuffer {
    int width;
    int height;
    int roi_x, roi_y, full_w, full_h;
    bool has_baked_geom;
    bool lens_baked;
    float bake_cx0, bake_cy0, bake_cw, bake_ch;
    float bake_rot, bake_pv, bake_ph;
    int bake_orig_w, bake_orig_h;
    float *rgba;
    float *rgba_orig;
    char camera_make[64];
    char camera_model[64];
    char lens_model[128];
    float focal_len;
    float aperture;
    float distance;
    pthread_mutex_t cache_mtx;
    float *cache_rgba;
    size_t cache_bytes;
    PlParams cache_params;
    bool has_cache;
};

static inline int clampi(int v, int lo, int hi) { return v < lo ? lo : (v > hi ? hi : v); }
static inline float clampf(float v, float lo, float hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

static inline float srgb_to_linear(float c) {
    if (c <= 0.04045f) return c / 12.92f;
    return powf((c + 0.055f) / 1.055f, 2.4f);
}

static float g_srgb_lut[4097];
static bool g_srgb_lut_ready = false;
static inline float linear_to_srgb(float c) {
    if (c <= 0.0f) return 0.0f;
    if (c >= 1.0f) return 1.0f;
    if (!g_srgb_lut_ready) {
        for (int i = 0; i <= 4096; i++) {
            float x = (float)i / 4096.0f;
            g_srgb_lut[i] = (x <= 0.0031308f) ? (12.92f * x) : (1.055f * powf(x, 1.0f / 2.4f) - 0.055f);
        }
        g_srgb_lut_ready = true;
    }
    float f = c * 4096.0f;
    int idx = (int)f;
    if (idx >= 4096) return g_srgb_lut[4096];
    float t = f - (float)idx;
    return g_srgb_lut[idx] + (g_srgb_lut[idx + 1] - g_srgb_lut[idx]) * t;
}

static void init_default_mask(PlModuleMask *m) { pl_mask_init_defaults(m); }

void pl_params_init_defaults(PlParams *p) {
    memset(p, 0, sizeof(PlParams));
    p->wb_enabled = true;
    p->wb_temp = 5500.0f;
    p->wb_tint = 0.0f;
    p->denoise_enabled = false;
    p->denoise_luma = 0.12f;
    p->denoise_chroma = 0.18f;
    p->denoise_blotches = 0.15f;
    init_default_mask(&p->denoise_mask);
    p->cb_enabled = false;
    p->cb_vibrance = 0.0f;
    p->cb_saturation = 0.0f;
    p->cb_shadows_warm = 0.0f;
    p->cb_highlights_warm = 0.0f;
    init_default_mask(&p->cb_mask);

    p->lens_enabled = true;
    p->lens_distortion = true;
    p->lens_vignetting = true;
    p->lens_tca = true;
    p->exp_enabled = true;
    p->exp_ev = 0.0f;
    p->exp_black = 0.0f;
    p->exp_highlights = 0.0f;
    p->exp_shadows = 0.0f;
    init_default_mask(&p->exp_mask);
    p->agx_enabled = true;
    p->agx_contrast = 1.06f;
    p->agx_white_ev = 3.5f;
    p->agx_black_ev = -10.0f;
    p->agx_punch = 0.22f;
    p->agx_shoulder = 0.50f;
    p->agx_vignette = 0.0f;
    init_default_mask(&p->agx_mask);
    p->lc_enabled = false;
    p->lc_amount = 0.25f;
    p->lc_radius = 25.0f;
    init_default_mask(&p->lc_mask);
    p->sharp_enabled = false;
    p->sharp_amount = 0.45f;
    p->sharp_radius = 1.2f;
    p->sharp_threshold = 0.015f;
    init_default_mask(&p->sharp_mask);
    p->geom_enabled = false;
    p->rotate_deg = 0.0f;
    p->persp_v = 0.0f;
    p->persp_h = 0.0f;
    p->crop_enabled = false;
    p->crop_x = 0.0f;
    p->crop_y = 0.0f;
    p->crop_w = 1.0f;
    p->crop_h = 1.0f;
}

void pl_params_add_layer(PlParams *p, int kind) {
    if (!p || p->extra_count >= PL_MAX_EXTRA_LAYERS) return;
    int i = p->extra_count;
    PlExtraLayer *L = p->extra_layers + i;
    memset(L, 0, sizeof(PlExtraLayer));
    L->enabled = true;
    L->kind = kind;
    init_default_mask(&L->mask);
    L->mask.type = PL_MASK_GRADIENT;
    L->mask.opacity = 1.0f;
    if (kind == PL_LAYER_EXPOSURE) { L->p1 = -0.7f; }
    else if (kind == PL_LAYER_AGX) { L->p1 = 1.15f; L->p2 = 4.0f; L->p3 = -8.0f; L->p4 = 0.2f; }
    else if (kind == PL_LAYER_LOCAL_CONTRAST) { L->p1 = 0.35f; L->p2 = 25.0f; }
    else if (kind == PL_LAYER_SHARPEN) { L->p1 = 0.65f; L->p2 = 1.2f; L->p3 = 0.015f; }
    else if (kind == PL_LAYER_COLOR_BALANCE) { L->p1 = 0.20f; L->p2 = 0.0f; L->p3 = 0.0f; L->p4 = 0.0f; }
    else if (kind == PL_LAYER_DENOISE) { L->p1 = 0.45f; L->p2 = 0.70f; }
    p->extra_count = i + 1;
}

void pl_params_remove_layer(PlParams *p, int idx) {
    if (!p || idx < 0 || idx >= p->extra_count) return;
    for (int j = idx; j < p->extra_count - 1; j++) {
        *(p->extra_layers + j) = *(p->extra_layers + j + 1);
    }
    p->extra_count--;
}

void pl_params_clear_layers(PlParams *p) { if (p) p->extra_count = 0; }
void pl_params_set_layer(PlParams *p, int idx, const PlExtraLayer *layer) {
    if (!p || !layer || idx < 0 || idx >= PL_MAX_EXTRA_LAYERS) return;
    *(p->extra_layers + idx) = *layer;
    if (idx + 1 > p->extra_count) p->extra_count = idx + 1;
}

const char* pl_engine_backend_info(void) {
    return pl_cl_device_name();
}
void pl_engine_set_gpu_enabled(bool enabled) { pl_cl_set_enabled(enabled); }

static inline void pl_baked_to_sensor_norm(const PlImageBuffer *src, float u, float v, float *out_rx, float *out_ry) {
    if (!src || !src->has_baked_geom) { *out_rx = u; *out_ry = v; return; }
    float nx = src->bake_cx0 + u * src->bake_cw;
    float ny = src->bake_cy0 + v * src->bake_ch;
    bool hg = (fabsf(src->bake_rot) > 0.01f || fabsf(src->bake_pv) > 0.001f || fabsf(src->bake_ph) > 0.001f);
    if (!hg) { *out_rx = nx; *out_ry = ny; return; }
    int ow = src->bake_orig_w > 0 ? src->bake_orig_w : src->width;
    int oh = src->bake_orig_h > 0 ? src->bake_orig_h : src->height;
    float rad = src->bake_rot * (float)M_PI / 180.0f;
    float cos_a = cosf(rad), sin_a = sinf(rad);
    float pv = src->bake_pv * 0.35f, ph = src->bake_ph * 0.35f;
    float asp = (float)ow / (float)oh;
    float auto_zoom = fmaxf(1.0f, fmaxf(fabsf(cos_a) + fabsf(sin_a) / asp, fabsf(cos_a) + fabsf(sin_a) * asp) * (1.0f + (fabsf(pv) + fabsf(ph)) * 0.45f));
    float dx = (nx - 0.5f) / auto_zoom, dy = (ny - 0.5f) / auto_zoom;
    float denom = fmaxf(0.25f, 1.0f + pv * dy + ph * dx);
    dx /= denom; dy /= denom;
    *out_rx = 0.5f + (dx * cos_a - dy * sin_a * ((float)oh / (float)ow));
    *out_ry = 0.5f + (dx * sin_a * ((float)ow / (float)oh) + dy * cos_a);
}

static inline float eval_mask_buf(const PlImageBuffer *src, const PlModuleMask *m, float u, float v, int w, int h, float r, float g, float b) {
    float rx = u, ry = v;
    int mw = w, mh = h;
    if (src && src->has_baked_geom) {
        pl_baked_to_sensor_norm(src, u, v, &rx, &ry);
        if (src->bake_orig_w > 0) mw = src->bake_orig_w;
        if (src->bake_orig_h > 0) mh = src->bake_orig_h;
    }
    return pl_eval_mask_pixel(m, rx, ry, mw, mh, r, g, b);
}

static float* build_mask_for_buf(const PlImageBuffer *src, const float *work, int w, int h, const PlModuleMask *m) {
    if (!src || !src->has_baked_geom) {
        size_t np = (size_t)w * (size_t)h;
        if (np > 250000ULL && w >= 64 && h >= 64 && m->mask_blur <= 0.0005f) {
            int hw = (w + 1) / 2, hh = (h + 1) / 2;
            float *map = (float*)malloc(np * sizeof(float)), *hmap = (float*)malloc((size_t)hw * (size_t)hh * sizeof(float));
            if (map && hmap) {
                int rx0 = src ? src->roi_x : 0, ry0 = src ? src->roi_y : 0, fw = (src && src->full_w > 0) ? src->full_w : w, fh = (src && src->full_h > 0) ? src->full_h : h;
                #pragma omp parallel for collapse(2)
                for (int hy = 0; hy < hh; hy++) for (int hx = 0; hx < hw; hx++) {
                    int x = hx * 2 < w ? hx * 2 : w - 1, y = hy * 2 < h ? hy * 2 : h - 1;
                    const float *px = work ? (work + ((size_t)y * w + x) * 4) : NULL;
                    hmap[(size_t)hy * hw + hx] = pl_eval_mask_pixel(m, ((float)(rx0 + x) + 0.5f) / (float)fw, ((float)(ry0 + y) + 0.5f) / (float)fh, fw, fh, px ? px[0] : 0.0f, px ? px[1] : 0.0f, px ? px[2] : 0.0f);
                }
                #pragma omp parallel for collapse(2)
                for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                    float fx = (float)x * 0.5f, fy = (float)y * 0.5f; int x0 = (int)fx, y0 = (int)fy, x1 = x0 + 1 < hw ? x0 + 1 : x0, y1 = y0 + 1 < hh ? y0 + 1 : y0;
                    float wx = fx - (float)x0, wy = fy - (float)y0;
                    map[(size_t)y * w + x] = (hmap[(size_t)y0 * hw + x0] * (1.0f - wx) + hmap[(size_t)y0 * hw + x1] * wx) * (1.0f - wy) + (hmap[(size_t)y1 * hw + x0] * (1.0f - wx) + hmap[(size_t)y1 * hw + x1] * wx) * wy;
                }
                free(hmap); return map;
            }
            free(map); free(hmap);
        }
        return pl_build_blurred_mask_roi(work, w, h, src ? src->roi_x : 0, src ? src->roi_y : 0, src ? src->full_w : w, src ? src->full_h : h, m);
    }
    size_t npix = (size_t)w * (size_t)h;
    float *map = (float*)malloc(npix * sizeof(float));
    if (!map) return NULL;
    int fw = src->full_w > 0 ? src->full_w : w;
    int fh = src->full_h > 0 ? src->full_h : h;
    int rx0 = src->roi_x, ry0 = src->roi_y;
    int ow = src->bake_orig_w > 0 ? src->bake_orig_w : fw;
    int oh = src->bake_orig_h > 0 ? src->bake_orig_h : fh;
    if (npix > 250000ULL && w >= 64 && h >= 64) {
        int hw = (w + 1) / 2, hh = (h + 1) / 2;
        float *hmap = (float*)malloc((size_t)hw * (size_t)hh * sizeof(float));
        if (hmap) {
            #pragma omp parallel for collapse(2)
            for (int hy = 0; hy < hh; hy++) {
                for (int hx = 0; hx < hw; hx++) {
                    int x = hx * 2 < w ? hx * 2 : w - 1;
                    int y = hy * 2 < h ? hy * 2 : h - 1;
                    float u = ((float)(rx0 + x) + 0.5f) / (float)fw;
                    float v = ((float)(ry0 + y) + 0.5f) / (float)fh;
                    float sx, sy;
                    pl_baked_to_sensor_norm(src, u, v, &sx, &sy);
                    const float *px = work ? (work + ((size_t)y * w + x) * 4) : NULL;
                    hmap[(size_t)hy * hw + hx] = pl_eval_mask_pixel(m, sx, sy, ow, oh, px ? px[0] : 0.0f, px ? px[1] : 0.0f, px ? px[2] : 0.0f);
                }
            }
            #pragma omp parallel for collapse(2)
            for (int y = 0; y < h; y++) {
                for (int x = 0; x < w; x++) {
                    float fx = (float)x * 0.5f, fy = (float)y * 0.5f;
                    int x0 = (int)fx, y0 = (int)fy;
                    int x1 = x0 + 1 < hw ? x0 + 1 : x0, y1 = y0 + 1 < hh ? y0 + 1 : y0;
                    float wx = fx - (float)x0, wy = fy - (float)y0;
                    float v0 = hmap[(size_t)y0 * hw + x0] * (1.0f - wx) + hmap[(size_t)y0 * hw + x1] * wx;
                    float v1 = hmap[(size_t)y1 * hw + x0] * (1.0f - wx) + hmap[(size_t)y1 * hw + x1] * wx;
                    map[(size_t)y * w + x] = v0 * (1.0f - wy) + v1 * wy;
                }
            }
            free(hmap);
            return map;
        }
    }
    #pragma omp parallel for collapse(2)
    for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
            float u = ((float)(rx0 + x) + 0.5f) / (float)fw;
            float v = ((float)(ry0 + y) + 0.5f) / (float)fh;
            float sx, sy;
            pl_baked_to_sensor_norm(src, u, v, &sx, &sy);
            const float *px = work ? (work + ((size_t)y * w + x) * 4) : NULL;
            map[(size_t)y * w + x] = pl_eval_mask_pixel(m, sx, sy, ow, oh, px ? px[0] : 0.0f, px ? px[1] : 0.0f, px ? px[2] : 0.0f);
        }
    }
    return map;
}

static inline float eval_mask_rgb(const PlModuleMask *m, float nx, float ny, int w, int h, float r, float g, float b) { return pl_eval_mask_pixel(m, nx, ny, w, h, r, g, b); }

static bool is_raw_ext(const char *path) {
    const char *dot = strrchr(path, '.');
    if (!dot) return false;
    char ext[16] = {0};
    for (int i = 0; i < 15 && *(dot + i); i++) *(ext + i) = (char)tolower((unsigned char)*(dot + i));
    return (!strcmp(ext, ".cr2") || !strcmp(ext, ".cr3") || !strcmp(ext, ".nef") ||
            !strcmp(ext, ".arw") || !strcmp(ext, ".dng") || !strcmp(ext, ".orf") ||
            !strcmp(ext, ".rw2") || !strcmp(ext, ".raf") || !strcmp(ext, ".pef") || !strcmp(ext, ".srw"));
}

static PlImageBuffer* resize_linear_buffer(PlImageBuffer *src, int max_long_edge) {
    if (!src || max_long_edge <= 0) return src;
    int long_side = src->width > src->height ? src->width : src->height;
    if (long_side <= max_long_edge) return src;

    double scale = (double)max_long_edge / (double)long_side;
    int nw = (int)round(src->width * scale);
    int nh = (int)round(src->height * scale);
    if (nw < 1) nw = 1;
    if (nh < 1) nh = 1;

    PlImageBuffer *dst = (PlImageBuffer*)calloc(1, sizeof(PlImageBuffer));
    if (!dst) { pl_free_image(src); return NULL; }
    pthread_mutex_init(&dst->cache_mtx, NULL);
    dst->width = nw;
    dst->height = nh;
    dst->has_baked_geom = src->has_baked_geom;
    dst->lens_baked = src->lens_baked;
    dst->bake_cx0 = src->bake_cx0; dst->bake_cy0 = src->bake_cy0;
    dst->bake_cw = src->bake_cw; dst->bake_ch = src->bake_ch;
    dst->bake_rot = src->bake_rot; dst->bake_pv = src->bake_pv; dst->bake_ph = src->bake_ph;
    dst->bake_orig_w = src->bake_orig_w; dst->bake_orig_h = src->bake_orig_h;
    dst->rgba = (float*)malloc((size_t)nw * nh * 4 * sizeof(float));
    if (!dst->rgba) { free(dst); pl_free_image(src); return NULL; }
    memcpy(dst->camera_make, src->camera_make, sizeof(src->camera_make));
    memcpy(dst->camera_model, src->camera_model, sizeof(src->camera_model));
    memcpy(dst->lens_model, src->lens_model, sizeof(src->lens_model));
    dst->focal_len = src->focal_len;
    dst->aperture = src->aperture;
    dst->distance = src->distance;

    #pragma omp parallel for collapse(2)
    for (int y = 0; y < nh; y++) {
        for (int x = 0; x < nw; x++) {
            int x0 = (int)floorf((float)x * (float)src->width / (float)nw);
            int x1 = (int)ceilf((float)(x + 1) * (float)src->width / (float)nw);
            int y0 = (int)floorf((float)y * (float)src->height / (float)nh);
            int y1 = (int)ceilf((float)(y + 1) * (float)src->height / (float)nh);
            if (x0 < 0) x0 = 0;
            if (y0 < 0) y0 = 0;
            if (x1 > src->width) x1 = src->width;
            if (y1 > src->height) y1 = src->height;
            if (x1 <= x0) x1 = x0 + 1;
            if (y1 <= y0) y1 = y0 + 1;
            float s0 = 0.0f, s1 = 0.0f, s2 = 0.0f;
            int cnt = 0;
            for (int sy = y0; sy < y1; sy++) {
                const float *row = src->rgba + (size_t)sy * src->width * 4;
                for (int sx = x0; sx < x1; sx++) {
                    const float *sp = row + (size_t)sx * 4;
                    s0 += sp[0]; s1 += sp[1]; s2 += sp[2];
                    cnt++;
                }
            }
            float inv = 1.0f / (float)cnt;
            float *out = dst->rgba + ((size_t)y * nw + x) * 4;
            out[0] = s0 * inv; out[1] = s1 * inv; out[2] = s2 * inv; out[3] = 1.0f;
        }
    }
    pl_free_image(src);
    return dst;
}

static void apply_exif_orientation_buf(PlImageBuffer *buf, int orient) {
    if (!buf || !buf->rgba || orient <= 1 || orient > 8) return;
    int w = buf->width, h = buf->height;
    /* 3 = 180 deg, 6 = 90 CW, 8 = 270 CW (90 CCW) */
    if (orient == 3) {
        size_t n = (size_t)w * h;
        for (size_t i = 0; i < n / 2; i++) {
            float *a = buf->rgba + i * 4;
            float *b = buf->rgba + (n - 1 - i) * 4;
            for (int c = 0; c < 4; c++) { float t = a[c]; a[c] = b[c]; b[c] = t; }
        }
    } else if (orient == 6 || orient == 8) {
        int nw = h, nh = w;
        float *rot = (float*)malloc((size_t)nw * nh * 4 * sizeof(float));
        if (!rot) return;
        for (int y = 0; y < h; y++) {
            for (int x = 0; x < w; x++) {
                int dx = (orient == 6) ? (h - 1 - y) : y;
                int dy = (orient == 6) ? x : (w - 1 - x);
                memcpy(rot + ((size_t)dy * nw + dx) * 4, buf->rgba + ((size_t)y * w + x) * 4, 4 * sizeof(float));
            }
        }
        free(buf->rgba);
        buf->rgba = rot;
        buf->width = nw;
        buf->height = nh;
    }
}

static void pl_tune_mem(void) { static bool t = false; if (!t) { t = true; mallopt(M_ARENA_MAX, 4); mallopt(M_MMAP_THRESHOLD, 131072); } }
static PlImageBuffer* pl_load_image_internal(const char *path, int max_long_edge, const PlParams *params, bool is_export);

PlImageBuffer* pl_load_image_with_params(const char *path, int max_long_edge, int exif_orientation, const PlParams *params, bool is_export) {
    PlImageBuffer *b = pl_load_image_internal(path, max_long_edge, params, is_export);
    if (b && exif_orientation > 1) apply_exif_orientation_buf(b, exif_orientation);
    return b;
}

PlImageBuffer* pl_load_image_oriented(const char *path, int max_long_edge, int exif_orientation) {
    return pl_load_image_with_params(path, max_long_edge, exif_orientation, NULL, false);
}

static void apply_lensfun(float *rgba, int w, int h, const PlImageBuffer *meta_src, const PlParams *p);

PlImageBuffer *pl_bake_geometry(const PlImageBuffer *src, const PlParams *params) {
    if (!src || !src->rgba || !params) return NULL;
    int w = src->width, h = src->height;
    int cx0 = params->crop_enabled ? clampi((int)floorf(params->crop_x * w), 0, w - 2) : 0;
    int cy0 = params->crop_enabled ? clampi((int)floorf(params->crop_y * h), 0, h - 2) : 0;
    int cw  = params->crop_enabled ? clampi((int)roundf(params->crop_w * w), 2, w - cx0) : w;
    int ch  = params->crop_enabled ? clampi((int)roundf(params->crop_h * h), 2, h - cy0) : h;
    bool has_geom = params->geom_enabled && (fabsf(params->rotate_deg) > 0.01f || fabsf(params->persp_v) > 0.001f || fabsf(params->persp_h) > 0.001f);
    if (!params->crop_enabled && !has_geom) return NULL;
    PlImageBuffer *dst = (PlImageBuffer*)calloc(1, sizeof(PlImageBuffer));
    if (!dst) return NULL;
    pthread_mutex_init(&dst->cache_mtx, NULL);
    memcpy(dst->camera_make, src->camera_make, sizeof(src->camera_make));
    memcpy(dst->camera_model, src->camera_model, sizeof(src->camera_model));
    memcpy(dst->lens_model, src->lens_model, sizeof(src->lens_model));
    dst->focal_len = src->focal_len;
    dst->aperture = src->aperture;
    dst->distance = src->distance;
    dst->width = cw; dst->height = ch;
    dst->has_baked_geom = true;
    dst->bake_cx0 = (float)cx0 / (float)w;
    dst->bake_cy0 = (float)cy0 / (float)h;
    dst->bake_cw = (float)cw / (float)w;
    dst->bake_ch = (float)ch / (float)h;
    dst->bake_rot = has_geom ? params->rotate_deg : 0.0f;
    dst->bake_pv = has_geom ? params->persp_v : 0.0f;
    dst->bake_ph = has_geom ? params->persp_h : 0.0f;
    dst->bake_orig_w = w;
    dst->bake_orig_h = h;
    size_t src_bytes = (size_t)w * (size_t)h * 4 * sizeof(float);
    float *src_work = src->rgba;
    float *src_lens_tmp = NULL;
    if (params->lens_enabled && (params->lens_distortion || params->lens_vignetting || params->lens_tca) && src->camera_model[0] != '\0') {
        src_lens_tmp = (float*)malloc(src_bytes);
        if (src_lens_tmp) {
            memcpy(src_lens_tmp, src->rgba, src_bytes);
            apply_lensfun(src_lens_tmp, w, h, src, params);
            src_work = src_lens_tmp;
            dst->lens_baked = true;
        }
    }
    size_t bytes = (size_t)cw * (size_t)ch * 4 * sizeof(float);
    dst->rgba = (float*)malloc(bytes); dst->rgba_orig = (float*)malloc(bytes);
    if (!dst->rgba || !dst->rgba_orig) { free(src_lens_tmp); pl_free_image(dst); free(dst); return NULL; }
    if (!has_geom) {
        #pragma omp parallel for schedule(static)
        for (int y = 0; y < ch; y++) memcpy(dst->rgba + (size_t)y * cw * 4, src_work + ((size_t)(cy0 + y) * w + cx0) * 4, (size_t)cw * 4 * sizeof(float));
    } else {
        float rad = params->rotate_deg * (float)M_PI / 180.0f, cos_a = cosf(rad), sin_a = sinf(rad);
        float pv = params->persp_v * 0.35f, ph = params->persp_h * 0.35f, asp = (float)w / (float)h;
        float auto_zoom = fmaxf(1.0f, fmaxf(fabsf(cos_a) + fabsf(sin_a) / asp, fabsf(cos_a) + fabsf(sin_a) * asp) * (1.0f + (fabsf(pv) + fabsf(ph)) * 0.45f));
        #pragma omp parallel for collapse(2) schedule(static)
        for (int y = 0; y < ch; y++) for (int x = 0; x < cw; x++) {
            float nx = ((float)(cx0 + x) + 0.5f) / (float)w, ny = ((float)(cy0 + y) + 0.5f) / (float)h;
            float dx = (nx - 0.5f) / auto_zoom, dy = (ny - 0.5f) / auto_zoom;
            float denom = fmaxf(0.25f, 1.0f + pv * dy + ph * dx); dx /= denom; dy /= denom;
            float rx = 0.5f + (dx * cos_a - dy * sin_a * ((float)h / (float)w)), ry = 0.5f + (dx * sin_a * ((float)w / (float)h) + dy * cos_a);
            float *dp = dst->rgba + ((size_t)y * cw + x) * 4;
            if (rx < 0.0f || rx >= 1.0f || ry < 0.0f || ry >= 1.0f) { dp[0] = dp[1] = dp[2] = 0.0f; dp[3] = 1.0f; }
            else {
                float fx = rx * (float)(w - 1), fy = ry * (float)(h - 1);
                int x0 = clampi((int)floorf(fx), 0, w - 1), y0 = clampi((int)floorf(fy), 0, h - 1);
                int x1 = (x0 + 1 < w) ? x0 + 1 : x0, y1 = (y0 + 1 < h) ? y0 + 1 : y0;
                float wx = fx - (float)x0, wy = fy - (float)y0;
                const float *p00 = src_work + ((size_t)y0 * w + x0) * 4, *p10 = src_work + ((size_t)y0 * w + x1) * 4;
                const float *p01 = src_work + ((size_t)y1 * w + x0) * 4, *p11 = src_work + ((size_t)y1 * w + x1) * 4;
                for (int c = 0; c < 3; c++) dp[c] = (p00[c]*(1.0f-wx) + p10[c]*wx)*(1.0f-wy) + (p01[c]*(1.0f-wx) + p11[c]*wx)*wy;
                dp[3] = 1.0f;
            }
        }
    }
    free(src_lens_tmp);
    if (src->rgba_orig) {
        #pragma omp parallel for collapse(2)
        for (int y = 0; y < ch; y++) for (int x = 0; x < cw; x++) {
            float u = ((float)x + 0.5f) / (float)cw, v = ((float)y + 0.5f) / (float)ch, sx, sy;
            pl_baked_to_sensor_norm(dst, u, v, &sx, &sy);
            float fx = sx * (float)(w - 1), fy = sy * (float)(h - 1);
            float *dp = dst->rgba_orig + ((size_t)y * cw + x) * 4;
            if (fx < 0.0f || fy < 0.0f || fx > (float)(w - 1) || fy > (float)(h - 1)) { dp[0] = dp[1] = dp[2] = 0.0f; dp[3] = 1.0f; }
            else {
                int x0 = (int)fx, y0 = (int)fy, x1 = x0 + 1 < w ? x0 + 1 : x0, y1 = y0 + 1 < h ? y0 + 1 : y0;
                float wx = fx - (float)x0, wy = fy - (float)y0;
                const float *p00 = src->rgba_orig + ((size_t)y0 * w + x0) * 4, *p10 = src->rgba_orig + ((size_t)y0 * w + x1) * 4;
                const float *p01 = src->rgba_orig + ((size_t)y1 * w + x0) * 4, *p11 = src->rgba_orig + ((size_t)y1 * w + x1) * 4;
                for (int c = 0; c < 3; c++) dp[c] = (p00[c]*(1.0f-wx) + p10[c]*wx)*(1.0f-wy) + (p01[c]*(1.0f-wx) + p11[c]*wx)*wy;
                dp[3] = 1.0f;
            }
        }
    } else {
        memcpy(dst->rgba_orig, dst->rgba, bytes);
    }
    return dst;
}

PlImageBuffer* pl_downsample_buffer(const PlImageBuffer *src, int max_long_edge) {
    if (!src || !src->rgba) return NULL;
    int long_e = src->width > src->height ? src->width : src->height;
    if (max_long_edge <= 0 || long_e <= max_long_edge) return NULL;
    double scale = (double)max_long_edge / (double)long_e;
    int nw = (int)(src->width * scale + 0.5);
    int nh = (int)(src->height * scale + 0.5);
    if (nw < 1) nw = 1;
    if (nh < 1) nh = 1;
    PlImageBuffer *dst = (PlImageBuffer*)calloc(1, sizeof(PlImageBuffer));
    if (!dst) return NULL;
    pthread_mutex_init(&dst->cache_mtx, NULL);
    memcpy(dst->camera_make, src->camera_make, sizeof(src->camera_make));
    memcpy(dst->camera_model, src->camera_model, sizeof(src->camera_model));
    memcpy(dst->lens_model, src->lens_model, sizeof(src->lens_model));
    dst->focal_len = src->focal_len; dst->aperture = src->aperture; dst->distance = src->distance;
    dst->width = nw;
    dst->height = nh;
    dst->has_baked_geom = src->has_baked_geom;
    dst->lens_baked = src->lens_baked;
    dst->bake_cx0 = src->bake_cx0; dst->bake_cy0 = src->bake_cy0;
    dst->bake_cw = src->bake_cw; dst->bake_ch = src->bake_ch;
    dst->bake_rot = src->bake_rot; dst->bake_pv = src->bake_pv; dst->bake_ph = src->bake_ph;
    dst->bake_orig_w = src->bake_orig_w; dst->bake_orig_h = src->bake_orig_h;
    dst->rgba = (float*)malloc((size_t)nw * nh * 4 * sizeof(float));
    if (!dst->rgba) { free(dst); return NULL; }
    if (src->rgba_orig) dst->rgba_orig = (float*)malloc((size_t)nw * nh * 4 * sizeof(float));

    #pragma omp parallel for collapse(2)
    for (int y = 0; y < nh; y++) {
        for (int x = 0; x < nw; x++) {
            int x0 = (int)floorf((float)x * (float)src->width / (float)nw);
            int x1 = (int)ceilf((float)(x + 1) * (float)src->width / (float)nw);
            int y0 = (int)floorf((float)y * (float)src->height / (float)nh);
            int y1 = (int)ceilf((float)(y + 1) * (float)src->height / (float)nh);
            if (x0 < 0) x0 = 0;
            if (y0 < 0) y0 = 0;
            if (x1 > src->width) x1 = src->width;
            if (y1 > src->height) y1 = src->height;
            if (x1 <= x0) x1 = x0 + 1;
            if (y1 <= y0) y1 = y0 + 1;
            float sum0 = 0.0f, sum1 = 0.0f, sum2 = 0.0f, sum3 = 0.0f;
            int cnt = 0;
            for (int sy = y0; sy < y1; sy++) {
                const float *row = src->rgba + (size_t)sy * src->width * 4;
                for (int sx = x0; sx < x1; sx++) {
                    const float *sp = row + (size_t)sx * 4;
                    sum0 += *(sp + 0); sum1 += *(sp + 1); sum2 += *(sp + 2); sum3 += *(sp + 3);
                    cnt++;
                }
            }
            float inv = 1.0f / (float)cnt;
            float *dp = dst->rgba + ((size_t)y * nw + x) * 4;
            *(dp + 0) = sum0 * inv; *(dp + 1) = sum1 * inv; *(dp + 2) = sum2 * inv; *(dp + 3) = sum3 * inv;
            if (dst->rgba_orig && src->rgba_orig) {
                float o0 = 0.0f, o1 = 0.0f, o2 = 0.0f, o3 = 0.0f;
                for (int sy = y0; sy < y1; sy++) {
                    const float *row = src->rgba_orig + (size_t)sy * src->width * 4;
                    for (int sx = x0; sx < x1; sx++) {
                        const float *sp = row + (size_t)sx * 4;
                        o0 += *(sp + 0); o1 += *(sp + 1); o2 += *(sp + 2); o3 += *(sp + 3);
                    }
                }
                float *odp = dst->rgba_orig + ((size_t)y * nw + x) * 4;
                *(odp + 0) = o0 * inv; *(odp + 1) = o1 * inv; *(odp + 2) = o2 * inv; *(odp + 3) = o3 * inv;
            }
        }
    }
    return dst;
}

PlImageBuffer* pl_load_image(const char *path, int max_long_edge) {
    return pl_load_image_internal(path, max_long_edge, NULL, false);
}

static PlImageBuffer* pl_load_image_internal(const char *path, int max_long_edge, const PlParams *params, bool is_export) {
    pl_tune_mem();
    if (!path) return NULL;
    if (is_raw_ext(path)) {
        libraw_data_t *raw = libraw_init(0);
        if (!raw) return NULL;
        raw->params.use_camera_wb = 1;
        raw->params.use_auto_wb = 0;
        raw->params.output_bps = 16;
        *(raw->params.gamm + 0) = 1.0;
        *(raw->params.gamm + 1) = 1.0;
        raw->params.no_auto_bright = 1;
        raw->params.output_color = 4;
        raw->params.user_qual = (max_long_edge > 0 && max_long_edge <= 2400) ? 0 : (is_export ? 3 : 1);
        raw->params.med_passes = 0;
        raw->params.half_size = (max_long_edge > 0 && max_long_edge <= 2400) ? 1 : 0;
        raw->params.fbdd_noiserd = 0;

        if (libraw_open_file(raw, path) != LIBRAW_SUCCESS ||
            libraw_unpack(raw) != LIBRAW_SUCCESS) {
            libraw_close(raw);
            return NULL;
        }
        if (params && (params->ai_denoise_strength > 0.001f || params->ai_denoise_strength < -0.5f) &&
            ((is_export && params->ai_denoise_mode >= 1) || (!is_export && params->ai_denoise_mode == 2))) {
            char onnx_p[1024];
            build_ai_profile_path(raw->idata.make, raw->idata.model, onnx_p, sizeof(onnx_p));
            if (onnx_p[0] && access(onnx_p, R_OK) == 0 && raw->rawdata.raw_image) {
                raw->params.half_size = 0;
                float black = raw->color.black > 0 ? (float)raw->color.black : (float)raw->color.cblack[0];
                float white = (float)raw->color.maximum;
                if (white <= black) white = 16383.0f;
                int rw = raw->rawdata.sizes.raw_width;
                int rh = raw->rawdata.sizes.raw_height;
                char pdcal_p[1024];
                snprintf(pdcal_p, sizeof(pdcal_p), "%s", onnx_p);
                char *ext = strrchr(pdcal_p, '.');
                if (ext) snprintf(ext, sizeof(pdcal_p) - (size_t)(ext - pdcal_p), ".pdcal");
                raw->params.user_qual = (params->ai_denoise_strength < -0.5f) ? 1 : 2;
                pl_onnx_denoise_bayer(onnx_p, pdcal_p, raw->rawdata.raw_image, rw, rh, raw->idata.filters, black, white,
                                      raw->other.iso_speed, (!is_export && params->ai_denoise_mode == 2) ? 1.0 : (double)params->ai_denoise_strength, (double)params->ai_denoise_detail, pl_cl_is_available() ? 1 : 0);
            }
        }
        extern void pl_onnx_set_progress(float p);
        pl_onnx_set_progress(0.74f);
        if (libraw_dcraw_process(raw) != LIBRAW_SUCCESS) {
            libraw_close(raw);
            return NULL;
        }
        pl_onnx_set_progress(0.82f);
        int err = 0;
        libraw_processed_image_t *img = libraw_dcraw_make_mem_image(raw, &err);
        if (!img || img->type != LIBRAW_IMAGE_BITMAP || img->colors != 3 || img->bits != 16) {
            if (img) libraw_dcraw_clear_mem(img);
            libraw_close(raw);
            return NULL;
        }

        PlImageBuffer *buf = (PlImageBuffer*)calloc(1, sizeof(PlImageBuffer));
        if (!buf) { libraw_dcraw_clear_mem(img); libraw_close(raw); return NULL; }
        pthread_mutex_init(&buf->cache_mtx, NULL);
        buf->width = img->width;
        buf->height = img->height;
        buf->rgba = (float*)malloc((size_t)buf->width * buf->height * 4 * sizeof(float));
        if (!buf->rgba) { free(buf); libraw_dcraw_clear_mem(img); libraw_close(raw); return NULL; }
        snprintf(buf->camera_make, sizeof(buf->camera_make), "%s", raw->idata.make);
        snprintf(buf->camera_model, sizeof(buf->camera_model), "%s", raw->idata.model);
        const char *l_str = (*(raw->lens.Lens) != '\0') ? raw->lens.Lens : raw->lens.makernotes.Lens;
        snprintf(buf->lens_model, sizeof(buf->lens_model), "%s", l_str ? l_str : "");
        buf->focal_len = raw->other.focal_len;
        buf->aperture = raw->other.aperture;
        buf->distance = 5.0f;

        const uint16_t *src16 = (const uint16_t*)img->data;
        size_t npix = (size_t)buf->width * buf->height;
        const float raw_midgray_gain = 2.07f;
        #pragma omp parallel for /* +1.05 EV kompenzace highlight headroomu senzoru */
        for (size_t i = 0; i < npix; i++) {
            float pr = ((float)*(src16 + i * 3 + 0) / 65535.0f) * raw_midgray_gain;
            float pg = ((float)*(src16 + i * 3 + 1) / 65535.0f) * raw_midgray_gain;
            float pb = ((float)*(src16 + i * 3 + 2) / 65535.0f) * raw_midgray_gain;
            /* ProPhoto RGB (D50) -> Linear Rec.709/sRGB bez orezu stinu pred AgX */
            *(buf->rgba + i * 4 + 0) =  2.034367f * pr - 0.727634f * pg - 0.306733f * pb;
            *(buf->rgba + i * 4 + 1) = -0.228813f * pr + 1.231730f * pg - 0.002917f * pb;
            *(buf->rgba + i * 4 + 2) = -0.008565f * pr - 0.153269f * pg + 1.161834f * pb;
            *(buf->rgba + i * 4 + 3) = 1.0f;
        }
        libraw_dcraw_clear_mem(img);
        libraw_close(raw);
        PlImageBuffer *res_buf = resize_linear_buffer(buf, max_long_edge);
        if (res_buf && !is_export && params && params->ai_denoise_mode == 2 && params->ai_denoise_detail >= -0.5f) {
            /* rgba_orig se nacte jen pokud jeste neexistuje (pri zmene Detail se preda z predchoziho bufferu) */
            if (params->ai_denoise_strength >= -0.5f) {
                PlParams p0 = *params; p0.ai_denoise_mode = 0;
                PlImageBuffer *ob = pl_load_image_internal(path, max_long_edge, &p0, false);
                if (ob && ob->width == res_buf->width && ob->height == res_buf->height) { res_buf->rgba_orig = ob->rgba; ob->rgba = NULL; }
                if (ob) { pl_free_image(ob); free(ob); }
            }
        }
        return res_buf;
    } else {
        GError *gerr = NULL;
        GdkPixbuf *pb_raw = (max_long_edge > 0) ? gdk_pixbuf_new_from_file_at_scale(path, max_long_edge, max_long_edge, TRUE, &gerr) : gdk_pixbuf_new_from_file(path, &gerr);
        if (!pb_raw) { if (gerr) g_error_free(gerr); return NULL; }
        GdkPixbuf *pb = gdk_pixbuf_apply_embedded_orientation(pb_raw);
        g_object_unref(pb_raw);
        if (!pb) return NULL;

        PlImageBuffer *buf = (PlImageBuffer*)calloc(1, sizeof(PlImageBuffer));
        if (!buf) { g_object_unref(pb); return NULL; }
        pthread_mutex_init(&buf->cache_mtx, NULL);
        buf->width = gdk_pixbuf_get_width(pb);
        buf->height = gdk_pixbuf_get_height(pb);
        int n_ch = gdk_pixbuf_get_n_channels(pb);
        int rs = gdk_pixbuf_get_rowstride(pb);
        const uint8_t *px = gdk_pixbuf_get_pixels(pb);
        buf->rgba = (float*)malloc((size_t)buf->width * buf->height * 4 * sizeof(float));
        if (!buf->rgba) { g_object_unref(pb); free(buf); return NULL; }

        #pragma omp parallel for collapse(2)
        for (int y = 0; y < buf->height; y++) {
            for (int x = 0; x < buf->width; x++) {
                const uint8_t *p = px + (size_t)y * (size_t)rs + (size_t)x * (size_t)n_ch;
                float *o = buf->rgba + ((size_t)y * buf->width + x) * 4;
                float r0 = srgb_to_linear((float)p[0] / 255.0f);
                *(o + 0) = r0;
                *(o + 1) = (n_ch >= 2) ? srgb_to_linear((float)p[1] / 255.0f) : r0;
                *(o + 2) = (n_ch >= 3) ? srgb_to_linear((float)p[2] / 255.0f) : r0;
                *(o + 3) = 1.0f;
            }
        }
        g_object_unref(pb);
        return resize_linear_buffer(buf, max_long_edge);
    }
}

static void pl_crash_handler(int sig) {
    const char *home = getenv("HOME");
    if (home) {
        char dir[1024], path[1024];
        snprintf(dir, sizeof(dir), "%s/.cache/photolab", home);
        g_mkdir_with_parents(dir, 0755);
        snprintf(path, sizeof(path), "%s/crash.log", dir);
        FILE *f = fopen(path, "w");
        if (f) {
            fprintf(f, "PhotoLab v3.9.115 crash signal: %d\n", sig);
            fflush(f);
            void *bt[64];
            int n = backtrace(bt, 64);
            backtrace_symbols_fd(bt, n, fileno(f));
            fclose(f);
        }
    }
    signal(sig, SIG_DFL);
    raise(sig);
}

void pl_init_memory_tuning(void) {
    signal(SIGSEGV, pl_crash_handler);
    signal(SIGABRT, pl_crash_handler); mallopt(M_ARENA_MAX, 2); mallopt(M_MMAP_THRESHOLD, 131072); mallopt(M_TRIM_THRESHOLD, 131072); }

static pthread_mutex_t g_roi_mtx = PTHREAD_MUTEX_INITIALIZER;
static const PlImageBuffer *g_roi_src = NULL;
static int g_roi_x = 0, g_roi_y = 0, g_roi_w = 0, g_roi_h = 0;
static PlParams g_roi_params;
static float *g_roi_rgba = NULL;
static size_t g_roi_bytes = 0;

static void pl_clear_roi_cache_for(const PlImageBuffer *src) {
    pthread_mutex_lock(&g_roi_mtx);
    if (!src || g_roi_src == src) {
        free(g_roi_rgba);
        g_roi_rgba = NULL;
        g_roi_bytes = 0;
        g_roi_src = NULL;
    }
    pthread_mutex_unlock(&g_roi_mtx);
}

void pl_release_gpu_cache(void) {
    pl_clear_roi_cache_for(NULL);
    pl_cl_release_buffers();
    malloc_trim(0);
}

void pl_adopt_orig_buffer(PlImageBuffer *dst, PlImageBuffer *src) {
    if (!dst || !src || !src->rgba_orig || dst->width != src->width || dst->height != src->height) return;
    free(dst->rgba_orig);
    dst->rgba_orig = src->rgba_orig;
    src->rgba_orig = NULL;
}

void pl_free_image(PlImageBuffer *buf) {
    if (!buf) return;
    pl_clear_roi_cache_for(buf);
    pthread_mutex_destroy(&buf->cache_mtx);
    free(buf->cache_rgba);
    free(buf->rgba);
    free(buf->rgba_orig);
    buf->cache_rgba = NULL;
    buf->rgba = NULL;
    buf->rgba_orig = NULL;
}

int pl_image_width(const PlImageBuffer *buf) { return buf ? buf->width : 0; }
int pl_image_height(const PlImageBuffer *buf) { return buf ? buf->height : 0; }

static void box_blur_rgb(const float *src, float *dst, float *tmp, int w, int h, int r) {
    if (r < 1) { memcpy(dst, src, (size_t)w * h * 4 * sizeof(float)); return; }
    if (r >= w) r = w - 1;
    if (r >= h) r = h - 1;
    if (r < 1) { memcpy(dst, src, (size_t)w * h * 4 * sizeof(float)); return; }
    float inv = 1.0f / (float)(2 * r + 1);
    #pragma omp parallel for
    for (int y = 0; y < h; y++) {
        const float *row = src + (size_t)y * w * 4;
        float *trow = tmp + (size_t)y * w * 4;
        float sr = 0, sg = 0, sb = 0;
        for (int k = -r; k <= r; k++) {
            int cx = k < 0 ? 0 : (k >= w ? w - 1 : k);
            sr += row[cx*4+0]; sg += row[cx*4+1]; sb += row[cx*4+2];
        }
        for (int x = 0; x < w; x++) {
            trow[x*4+0] = sr * inv; trow[x*4+1] = sg * inv; trow[x*4+2] = sb * inv; trow[x*4+3] = 1.0f;
            int xa = x + r + 1; if (xa >= w) xa = w - 1;
            int xs = x - r;     if (xs < 0)  xs = 0;
            sr += row[xa*4+0] - row[xs*4+0]; sg += row[xa*4+1] - row[xs*4+1]; sb += row[xa*4+2] - row[xs*4+2];
        }
    }
    #pragma omp parallel for
    for (int x = 0; x < w; x++) {
        float sr = 0, sg = 0, sb = 0;
        for (int k = -r; k <= r; k++) {
            int cy = k < 0 ? 0 : (k >= h ? h - 1 : k);
            const float *tp = tmp + ((size_t)cy * w + x) * 4;
            sr += tp[0]; sg += tp[1]; sb += tp[2];
        }
        for (int y = 0; y < h; y++) {
            float *dp = dst + ((size_t)y * w + x) * 4;
            dp[0] = sr * inv; dp[1] = sg * inv; dp[2] = sb * inv; dp[3] = 1.0f;
            int ya = y + r + 1; if (ya >= h) ya = h - 1;
            int ys = y - r;     if (ys < 0)  ys = 0;
            const float *pa = tmp + ((size_t)ya * w + x) * 4;
            const float *ps = tmp + ((size_t)ys * w + x) * 4;
            sr += pa[0] - ps[0]; sg += pa[1] - ps[1]; sb += pa[2] - ps[2];
        }
    }
}

static int cmp_float_asc(const void *a, const void *b) {
    float fa = *(const float*)a, fb = *(const float*)b;
    return (fa > fb) - (fa < fb);
}

void pl_compute_auto_agx(const PlImageBuffer *img, PlParams *p) {
    if (!img || !img->rgba || !p) return;
    size_t npix = (size_t)img->width * img->height;
    float ev_mul = powf(2.0f, p->exp_enabled ? p->exp_ev : 0.0f);
    int max_s = 16000;
    float *vals = (float*)malloc((size_t)max_s * sizeof(float));
    if (!vals) return;
    size_t step = npix > (size_t)max_s ? npix / (size_t)max_s : 1;
    int cnt = 0;
    for (size_t i = 0; i < npix && cnt < max_s; i += step) {
        const float *px = img->rgba + i * 4;
        float l = (0.2126f * *(px + 0) + 0.7152f * *(px + 1) + 0.0722f * *(px + 2)) * ev_mul;
        if (l > 1e-5f) *(vals + cnt++) = l;
    }
    if (cnt > 20) {
        qsort(vals, (size_t)cnt, sizeof(float), cmp_float_asc);
        float lo = *(vals + (int)(cnt * 0.02f));
        float q25 = *(vals + (int)(cnt * 0.25f));
        float med = *(vals + (int)(cnt * 0.50f));
        float hi = *(vals + (int)(cnt * 0.990f));
        /* Posuvniky Exposure (EV, Highlights, Shadows) nechavame ciste na 0.00 */
        (void)q25;
        (void)med;
        float w_ev = clampf(log2f(fmaxf(hi, 0.28f) / 0.18f) + 0.25f, 2.5f, 6.2f);
        float b_ev = clampf(log2f(fmaxf(lo, 2e-4f) / 0.18f) - 0.20f, -9.0f, -4.5f);
        p->agx_white_ev = roundf(w_ev * 10.0f) / 10.0f;
        p->agx_black_ev = roundf(b_ev * 5.0f) / 5.0f;
    }
    free(vals);
}

void pl_compute_wb_from_point(const PlImageBuffer *img, float nx, float ny, PlParams *p) {
    if (!img || !img->rgba || !p) return;
    int cx = (int)clampf(nx * img->width, 0.0f, (float)(img->width - 1));
    int cy = (int)clampf(ny * img->height, 0.0f, (float)(img->height - 1));
    double sr = 0, sg = 0, sb = 0;
    int cnt = 0;
    for (int dy = -4; dy <= 4; dy++) {
        for (int dx = -4; dx <= 4; dx++) {
            int x = cx + dx, y = cy + dy;
            if (x < 0 || x >= img->width || y < 0 || y >= img->height) continue;
            const float *px = img->rgba + ((size_t)y * img->width + x) * 4;
            sr += *(px + 0); sg += *(px + 1); sb += *(px + 2);
            cnt++;
        }
    }
    if (cnt == 0 || sg <= 1e-6) return;
    sr /= cnt; sg /= cnt; sb /= cnt;
    double rb_mid = sqrt(fmax(sr, 1e-6) * fmax(sb, 1e-6));
    float req_r = (float)(rb_mid / fmax(sr, 1e-6));
    float req_g = (float)(rb_mid / fmax(sg, 1e-6));
    float req_b = (float)(rb_mid / fmax(sb, 1e-6));
    float new_tint = clampf(-log2f(clampf(req_g, 0.12f, 3.5f)) / 0.45f, -2.5f, 2.5f);
    float mired_shift = 135.0f * log2f(clampf(req_r / fmaxf(req_b, 1e-4f), 0.005f, 200.0f)) * 0.5f;
    float inv_t = (1000000.0f / 5500.0f) - mired_shift;
    float new_temp = clampf(1000000.0f / fmaxf(inv_t, 50.0f), 1400.0f, 12000.0f);
    p->wb_enabled = true;
    p->wb_temp = roundf(new_temp / 10.0f) * 10.0f;
    p->wb_tint = roundf(new_tint * 50.0f) / 50.0f;
}

static lfDatabase *g_lensfun_db = NULL;

static void load_xml_dir_into_lf(lfDatabase *ldb, const char *dirpath) {
    GDir *d = g_dir_open(dirpath, 0, NULL);
    if (!d) return;
    const char *name;
    while ((name = g_dir_read_name(d)) != NULL) {
        if (g_str_has_suffix(name, ".xml")) {
            char full[768];
            snprintf(full, sizeof(full), "%s/%s", dirpath, name);
            lf_db_load_file(ldb, full);
        }
    }
    g_dir_close(d);
}

static pthread_mutex_t g_lf_mtx = PTHREAD_MUTEX_INITIALIZER;

static lfDatabase* get_lensfun_db(void) {
    pthread_mutex_lock(&g_lf_mtx);
    if (!g_lensfun_db) {
        lfDatabase *ldb = lf_db_new();
        if (ldb) {
            lf_db_load(ldb);
            load_xml_dir_into_lf(ldb, "/var/lib/lensfun-updates/version_1");
            const char *home = getenv("HOME");
            if (home && *home) {
                char udir[512];
                snprintf(udir, sizeof(udir), "%s/.local/share/lensfun/updates/version_1", home);
                load_xml_dir_into_lf(ldb, udir);
            }
            g_lensfun_db = ldb;
        }
    }
    lfDatabase *res = g_lensfun_db;
    pthread_mutex_unlock(&g_lf_mtx);
    return res;
}

static const lfLens* find_lens_smart(lfDatabase *ldb, const lfCamera *cam, const char *raw_lens) {
    if (!ldb || !raw_lens || *raw_lens == '\0') return NULL;

    char norm[160];
    memset(norm, 0, sizeof(norm));
    if ((strncmp(raw_lens, "RF", 2) == 0 || strncmp(raw_lens, "EF", 2) == 0) && *(raw_lens + 2) != ' ' && *(raw_lens + 2) != '-') {
        snprintf(norm, sizeof(norm), "Canon %.2s %s", raw_lens, raw_lens + 2);
    } else if ((strncmp(raw_lens, "EF-S", 4) == 0 || strncmp(raw_lens, "EF-M", 4) == 0) && *(raw_lens + 4) != ' ') {
        snprintf(norm, sizeof(norm), "Canon %.4s %s", raw_lens, raw_lens + 4);
    } else {
        snprintf(norm, sizeof(norm), "%s", raw_lens);
    }

    const lfCamera *try_cams[2] = { cam, NULL };
    const char *try_names[2] = { norm, raw_lens };
    for (int c = 0; c < 2; c++) {
        for (int n = 0; n < 2; n++) {
            const lfLens **lenses = lf_db_find_lenses_hd(ldb, try_cams[c], NULL, try_names[n], LF_SEARCH_LOOSE);
            if (lenses && *lenses) {
                const lfLens *res = *lenses;
                lf_free(lenses);
                return res;
            }
            if (lenses) lf_free(lenses);
        }
    }
    return NULL;
}

static void sanitize_cam_str(const char *src, char *dst, size_t max_len) {
    size_t j = 0;
    for (size_t i = 0; src && src[i] && j < max_len - 1; i++) {
        char ch = src[i];
        if ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') || ch == '-' || ch == '_')
            dst[j++] = ch;
        else if (ch == ' ')
            dst[j++] = '_';
    }
    dst[j] = '\0';
}

static void build_ai_profile_path(const char *make, const char *model, char *out_onnx, size_t max_len) {
    out_onnx[0] = '\0';
    if (!model || !model[0]) return;
    const char *home = getenv("HOME");
    if (!home) return;
    char s_model[128], s_make[64];
    sanitize_cam_str(model, s_model, sizeof(s_model));
    snprintf(out_onnx, max_len, "%s/.config/photostudio/sensor_profiles/%s.onnx", home, s_model);
    if (access(out_onnx, R_OK) == 0) return;

    if (make && make[0]) {
        sanitize_cam_str(make, s_make, sizeof(s_make));
        char cand[1024];
        snprintf(cand, sizeof(cand), "%s/.config/photostudio/sensor_profiles/%s_%s.onnx", home, s_make, s_model);
        if (access(cand, R_OK) == 0) snprintf(out_onnx, max_len, "%s", cand);
    }
}

void pl_get_image_ai_profile_info(const PlImageBuffer *img, char *out_buf, int buf_len) {
    if (!out_buf || buf_len <= 0) return;
    out_buf[0] = '\0';
    if (!img || !img->camera_model[0]) {
        snprintf(out_buf, (size_t)buf_len, "RAW file required for AI Sensor Denoise");
        return;
    }
    char onnx_p[1024];
    build_ai_profile_path(img->camera_make, img->camera_model, onnx_p, sizeof(onnx_p));
    if (onnx_p[0] && access(onnx_p, R_OK) == 0) {
        snprintf(out_buf, (size_t)buf_len, "Profile ready: %s (.onnx)", img->camera_model);
    } else {
        snprintf(out_buf, (size_t)buf_len, "No AI profile for %s (calibrate in PhotoDenoise)", img->camera_model);
    }
}

void pl_get_image_lens_info(const PlImageBuffer *img, char *out_buf, int buf_len) {
    if (!out_buf || buf_len <= 0) return;
    *out_buf = '\0';
    if (!img) return;
    lfDatabase *ldb = get_lensfun_db();
    const lfCamera *cam = NULL;
    const lfLens *lens = NULL;
    if (ldb && *(img->camera_model)) {
        const lfCamera **cams = lf_db_find_cameras(ldb, img->camera_make, img->camera_model);
        if (!cams || !(*cams)) { if (cams) lf_free(cams); cams = lf_db_find_cameras(ldb, NULL, img->camera_model); }
        if (cams && *cams) cam = *cams;
        if (cams) lf_free(cams);
        if (*(img->lens_model)) {
            lens = find_lens_smart(ldb, cam, img->lens_model);
        }
    }
    if (lens) {
        snprintf(out_buf, (size_t)buf_len, "Matched: %s (%s)", lens->Model ? lens->Model : img->lens_model, cam && cam->Model ? cam->Model : img->camera_model);
    } else if (*(img->lens_model)) {
        snprintf(out_buf, (size_t)buf_len, "EXIF: %s (no Lensfun profile)", img->lens_model);
    } else {
        snprintf(out_buf, (size_t)buf_len, "No lens metadata");
    }
}

static inline void sample_rgb_bilinear(const float *buf, int w, int h, float fx, float fy, float *r, float *g, float *b) {
    fx = clampf(fx, 0.0f, (float)(w - 1));
    fy = clampf(fy, 0.0f, (float)(h - 1));
    int x0 = (int)fx, y0 = (int)fy;
    int x1 = (x0 + 1 < w) ? x0 + 1 : x0;
    int y1 = (y0 + 1 < h) ? y0 + 1 : y0;
    float tx = fx - x0, ty = fy - y0;
    float w00 = (1.0f - tx) * (1.0f - ty);
    float w10 = tx * (1.0f - ty);
    float w01 = (1.0f - tx) * ty;
    float w11 = tx * ty;
    const float *p00 = buf + ((size_t)y0 * w + x0) * 4;
    const float *p10 = buf + ((size_t)y0 * w + x1) * 4;
    const float *p01 = buf + ((size_t)y1 * w + x0) * 4;
    const float *p11 = buf + ((size_t)y1 * w + x1) * 4;
    *r = *(p00 + 0) * w00 + *(p10 + 0) * w10 + *(p01 + 0) * w01 + *(p11 + 0) * w11;
    *g = *(p00 + 1) * w00 + *(p10 + 1) * w10 + *(p01 + 1) * w01 + *(p11 + 1) * w11;
    *b = *(p00 + 2) * w00 + *(p10 + 2) * w10 + *(p01 + 2) * w01 + *(p11 + 2) * w11;
}

static void apply_lensfun(float *rgba, int w, int h, const PlImageBuffer *meta_src, const PlParams *p) {
    if (!p->lens_enabled || !meta_src || *(meta_src->camera_model) == '\0') return;
    if (!p->lens_vignetting && !p->lens_distortion && !p->lens_tca) return;

    lfDatabase *ldb = get_lensfun_db();
    if (!ldb) return;

    const lfCamera **cams = lf_db_find_cameras(ldb, meta_src->camera_make, meta_src->camera_model);
    if (!cams || !(*cams)) { if (cams) lf_free(cams); cams = lf_db_find_cameras(ldb, NULL, meta_src->camera_model); }
    const lfCamera *cam = (cams && *cams) ? *cams : NULL;

    const lfLens *lens = find_lens_smart(ldb, cam, meta_src->lens_model);
    if (!lens) { if (cams) lf_free(cams); return; }

    float min_f = lens->MinFocal > 0.0f ? lens->MinFocal : 10.0f;
    float max_f = lens->MaxFocal > 0.0f ? lens->MaxFocal : 1000.0f;
    float focal = meta_src->focal_len > 0.0f ? clampf(meta_src->focal_len, min_f, max_f) : min_f;
    float apert = meta_src->aperture > 0.0f ? meta_src->aperture : (lens->MinAperture > 0.0f ? lens->MinAperture : 4.0f);
    float dist = meta_src->distance > 0.0f ? meta_src->distance : 5.0f;
    float crop_f = lens->CropFactor > 0.0f ? lens->CropFactor : (cam && cam->CropFactor > 0.0f ? cam->CropFactor : 1.0f);

    int flags = 0;
    if (p->lens_vignetting) flags |= LF_MODIFY_VIGNETTING;
    if (p->lens_distortion) flags |= LF_MODIFY_DISTORTION;
    if (p->lens_tca)        flags |= LF_MODIFY_TCA;

    lfModifier *mod = lf_modifier_new(lens, crop_f, w, h);
    if (!mod) { if (cams) lf_free(cams); return; }

    int active_flags = lf_modifier_initialize(mod, lens, LF_PF_F32, focal, apert, dist, 1.0f, LF_RECTILINEAR, flags, false);
    if (p->lens_distortion && (active_flags & LF_MODIFY_DISTORTION)) {
        float auto_sc = lf_modifier_get_auto_scale(mod, false);
        if (auto_sc > 0.2f && auto_sc < 4.0f) {
            lf_modifier_destroy(mod);
            mod = lf_modifier_new(lens, crop_f, w, h);
            if (!mod) { if (cams) lf_free(cams); return; }
            active_flags = lf_modifier_initialize(mod, lens, LF_PF_F32, focal, apert, dist, auto_sc, LF_RECTILINEAR, flags | LF_MODIFY_SCALE, false);
        }
    }

    if ((active_flags & LF_MODIFY_VIGNETTING) && p->lens_vignetting) {
        #pragma omp parallel for
        for (int y = 0; y < h; y++) {
            lf_modifier_apply_color_modification(mod, rgba + (size_t)y * w * 4, 0, y, w, 1, LF_CR_4(RED, GREEN, BLUE, UNKNOWN), w * 4 * sizeof(float));
        }
    }

    if ((active_flags & (LF_MODIFY_DISTORTION | LF_MODIFY_TCA)) && (p->lens_distortion || p->lens_tca)) {
        size_t npix = (size_t)w * h;
        float *src_copy = (float*)malloc(npix * 4 * sizeof(float));
        if (src_copy) {
            memcpy(src_copy, rgba, npix * 4 * sizeof(float));
            #pragma omp parallel
            {
                float *coords6 = (float*)malloc((size_t)w * 6 * sizeof(float));
                float *coords2 = (float*)malloc((size_t)w * 2 * sizeof(float));
                #pragma omp for
                for (int y = 0; y < h; y++) {
                    if (coords6 && lf_modifier_apply_subpixel_geometry_distortion(mod, 0.0f, (float)y, w, 1, coords6)) {
                    for (int x = 0; x < w; x++) {
                        float rx = *(coords6 + x * 6 + 0), ry = *(coords6 + x * 6 + 1);
                        float gx = *(coords6 + x * 6 + 2), gy = *(coords6 + x * 6 + 3);
                        float bx = *(coords6 + x * 6 + 4), by = *(coords6 + x * 6 + 5);
                        float rr, gg, bb, d1, d2;
                        sample_rgb_bilinear(src_copy, w, h, rx, ry, &rr, &d1, &d2);
                        sample_rgb_bilinear(src_copy, w, h, gx, gy, &d1, &gg, &d2);
                        sample_rgb_bilinear(src_copy, w, h, bx, by, &d1, &d2, &bb);
                        float *dst = rgba + ((size_t)y * w + x) * 4;
                        *(dst + 0) = rr; *(dst + 1) = gg; *(dst + 2) = bb;
                    }
                } else if (coords2 && lf_modifier_apply_geometry_distortion(mod, 0.0f, (float)y, w, 1, coords2)) {
                    for (int x = 0; x < w; x++) {
                        float sx = *(coords2 + x * 2 + 0), sy = *(coords2 + x * 2 + 1);
                        float rr, gg, bb;
                        sample_rgb_bilinear(src_copy, w, h, sx, sy, &rr, &gg, &bb);
                        float *dst = rgba + ((size_t)y * w + x) * 4;
                        *(dst + 0) = rr; *(dst + 1) = gg; *(dst + 2) = bb;
                    }
                }
                }
                free(coords2);
                free(coords6);
            }
            free(src_copy);
        }
    }

    lf_modifier_destroy(mod);
    if (cams) lf_free(cams);
}



static void gf_box_blur_1ch(const float *src, float *dst, float *tmp, int w, int h, int rad) {
    if (rad <= 0) { memcpy(dst, src, (size_t)w * h * sizeof(float)); return; }
    if (rad >= w) rad = w - 1;
    if (rad >= h) rad = h - 1;
    if (rad <= 0) { memcpy(dst, src, (size_t)w * h * sizeof(float)); return; }
    #pragma omp parallel for
    for (int y = 0; y < h; y++) {
        const float *row = src + (size_t)y * w;
        float *trow = tmp + (size_t)y * w;
        double acc = 0.0;
        for (int k = -rad; k <= rad; k++) {
            int cx = k < 0 ? 0 : (k >= w ? w - 1 : k);
            acc += row[cx];
        }
        double inv = 1.0 / (2 * rad + 1);
        for (int x = 0; x < w; x++) {
            trow[x] = (float)(acc * inv);
            int x_add = x + rad + 1; if (x_add >= w) x_add = w - 1;
            int x_sub = x - rad;     if (x_sub < 0)  x_sub = 0;
            acc += row[x_add] - row[x_sub];
        }
    }
    #pragma omp parallel for
    for (int x = 0; x < w; x++) {
        double acc = 0.0;
        for (int k = -rad; k <= rad; k++) {
            int cy = k < 0 ? 0 : (k >= h ? h - 1 : k);
            acc += tmp[(size_t)cy * w + x];
        }
        double inv = 1.0 / (2 * rad + 1);
        for (int y = 0; y < h; y++) {
            dst[(size_t)y * w + x] = (float)(acc * inv);
            int y_add = y + rad + 1; if (y_add >= h) y_add = h - 1;
            int y_sub = y - rad;     if (y_sub < 0)  y_sub = 0;
            acc += tmp[(size_t)y_add * w + x] - tmp[(size_t)y_sub * w + x];
        }
    }
}

static void guided_filter_1ch(const float *I, const float *p, float *q,
                              const float *mean_I, const float *var_I,
                              float *buf1, float *buf2, float *buf3,
                              int w, int h, int rad, float eps) {
    size_t n = (size_t)w * h;
    float *mean_p = buf1;
    float *cov_Ip = buf2;
    gf_box_blur_1ch(p, mean_p, buf3, w, h, rad);
    #pragma omp parallel for
    for (size_t i = 0; i < n; i++) cov_Ip[i] = I[i] * p[i];
    gf_box_blur_1ch(cov_Ip, cov_Ip, buf3, w, h, rad);
    #pragma omp parallel for
    for (size_t i = 0; i < n; i++) {
        float c = cov_Ip[i] - mean_I[i] * mean_p[i];
        float a = c / (var_I[i] + eps);
        float b = mean_p[i] - a * mean_I[i];
        buf1[i] = a;
        buf2[i] = b;
    }
    gf_box_blur_1ch(buf1, buf1, buf3, w, h, rad);
    gf_box_blur_1ch(buf2, buf2, buf3, w, h, rad);
    #pragma omp parallel for
    for (size_t i = 0; i < n; i++) q[i] = buf1[i] * I[i] + buf2[i];
}


static bool run_pixel_pipeline(const PlImageBuffer *src, const PlParams *p, float *work, bool use_cache) {
    PlImageBuffer *msrc = (PlImageBuffer*)src;
    int w = src->width, h = src->height;
    size_t npix = (size_t)w * h, bytes = npix * 4 * sizeof(float);
    if (use_cache) {
        pthread_mutex_lock(&msrc->cache_mtx);
        bool cache_hit = (msrc->has_cache && msrc->cache_rgba && msrc->cache_bytes == bytes &&
            msrc->cache_params.wb_enabled == p->wb_enabled &&
            fabsf(msrc->cache_params.wb_temp - p->wb_temp) < 0.01f && fabsf(msrc->cache_params.wb_tint - p->wb_tint) < 0.0001f &&
            msrc->cache_params.lens_enabled == p->lens_enabled && msrc->cache_params.lens_distortion == p->lens_distortion &&
            msrc->cache_params.lens_vignetting == p->lens_vignetting && msrc->cache_params.lens_tca == p->lens_tca &&
            msrc->cache_params.ai_denoise_mode == p->ai_denoise_mode &&
            (p->ai_denoise_strength <= -1.5f || fabsf(msrc->cache_params.ai_denoise_strength - p->ai_denoise_strength) < 0.001f) &&
            msrc->cache_params.denoise_enabled == p->denoise_enabled &&
            (!p->denoise_enabled || (fabsf(msrc->cache_params.denoise_luma - p->denoise_luma) < 0.001f &&
             fabsf(msrc->cache_params.denoise_chroma - p->denoise_chroma) < 0.001f &&
             fabsf(msrc->cache_params.denoise_blotches - p->denoise_blotches) < 0.001f &&
             fabsf(msrc->cache_params.denoise_diffuse - p->denoise_diffuse) < 0.001f &&
             p->denoise_mask.brush_count == 0 && memcmp(&msrc->cache_params.denoise_mask, &p->denoise_mask, sizeof(PlModuleMask)) == 0)));
        if (cache_hit) {
            memcpy(work, msrc->cache_rgba, bytes);
            pthread_mutex_unlock(&msrc->cache_mtx);
            return true;
        }
        pthread_mutex_unlock(&msrc->cache_mtx);
    }
    if (src->rgba_orig) {
        float st = (p->ai_denoise_mode == 2) ? clampf(p->ai_denoise_strength, 0.0f, 1.0f) : 0.0f;
        float inv = 1.0f - st;
        #pragma omp parallel for schedule(static)
        for (size_t i = 0; i < npix * 4; i++) work[i] = src->rgba_orig[i] * inv + src->rgba[i] * st;
    } else { memcpy(work, src->rgba, bytes); }

    if (p->wb_enabled) {
        float mired_shift = (1000000.0f / 5500.0f) - (1000000.0f / clampf(p->wb_temp, 1400.0f, 12000.0f));
        float r_mul = clampf(powf(2.0f, mired_shift / 135.0f), 0.05f, 16.0f);
        float b_mul = clampf(powf(2.0f, -mired_shift / 135.0f), 0.05f, 16.0f);
        float g_mul = clampf(powf(2.0f, -p->wb_tint * 0.45f), 0.12f, 3.5f);
        #pragma omp parallel for
        for (size_t i = 0; i < npix; i++) {
            *(work + i * 4 + 0) *= r_mul;
            *(work + i * 4 + 1) *= g_mul;
            *(work + i * 4 + 2) *= b_mul;
        }
    }

    if (!src->lens_baked) apply_lensfun(work, w, h, src, p);
    return false;
}

static void run_denoise_stage(const PlImageBuffer *src, const PlParams *p, float *work) {
    int w = src->width, h = src->height;
    size_t npix = (size_t)w * h;
    if (w >= 4 && h >= 4 && p->denoise_enabled && (p->denoise_luma > 0.005f || p->denoise_chroma > 0.005f || p->denoise_blotches > 0.005f || p->denoise_diffuse > 0.005f)) {
        float *dmask = NULL;
        if (p->denoise_mask.type != PL_MASK_NONE || p->denoise_mask.param_enabled || p->denoise_mask.inverted) {
            dmask = build_mask_for_buf(src, work, w, h, &p->denoise_mask);
        }
        float *orig_dn = dmask ? (float*)malloc(npix * 4 * sizeof(float)) : NULL;
        if (orig_dn) memcpy(orig_dn, work, npix * 4 * sizeof(float));
        bool gpu_done = pl_cl_run_wavelet_denoise(work, NULL, w, h, p->denoise_luma, p->denoise_chroma, p->denoise_blotches);
        if (!gpu_done) {
            float *cY = (float*)malloc(npix * sizeof(float)), *cCb = (float*)malloc(npix * sizeof(float)), *cCr = (float*)malloc(npix * sizeof(float));
            float *tY = (float*)malloc(npix * sizeof(float)), *tCb = (float*)malloc(npix * sizeof(float)), *tCr = (float*)malloc(npix * sizeof(float));
            float *aY = (float*)calloc(npix, sizeof(float)), *aCb = (float*)calloc(npix, sizeof(float)), *aCr = (float*)calloc(npix, sizeof(float));
            float *Yg = (float*)malloc(npix * sizeof(float));
            if (cY && cCb && cCr && tY && tCb && tCr && aY && aCb && aCr && Yg) {
                #pragma omp parallel for
                for (size_t i = 0; i < npix; i++) {
                    float ar = (2.0f * sqrtf(fmaxf(0.0f, work[i*4+0]) * 4096.0f + 0.375f)) / 128.005859f;
                    float ag = (2.0f * sqrtf(fmaxf(0.0f, work[i*4+1]) * 4096.0f + 0.375f)) / 128.005859f;
                    float ab = (2.0f * sqrtf(fmaxf(0.0f, work[i*4+2]) * 4096.0f + 0.375f)) / 128.005859f;
                    float y = 0.2126f * ar + 0.7152f * ag + 0.0722f * ab;
                    cY[i] = Yg[i] = y; cCb[i] = (ab - y) / 1.8556f; cCr[i] = (ar - y) / 1.5748f;
                }
                int steps[6] = { 1, 2, 4, 8, 16, 32 };
                for (int lvl = 0; lvl < 3; lvl++) {
                    int st = steps[lvl];
                    #pragma omp parallel for
                    for (int y = 0; y < h; y++) {
                        int row = y * w;
                        for (int x = 0; x < w; x++) {
                            int xm2 = abs(x - 2*st); if (xm2 >= w) xm2 = clampi(2*w - 2 - xm2, 0, w-1);
                            int xm1 = abs(x - st);   if (xm1 >= w) xm1 = clampi(2*w - 2 - xm1, 0, w-1);
                            int xp1 = x + st;        if (xp1 >= w) xp1 = clampi(2*w - 2 - xp1, 0, w-1);
                            int xp2 = x + 2*st;      if (xp2 >= w) xp2 = clampi(2*w - 2 - xp2, 0, w-1);
                            tY[row+x]  = (cY[row+xm2]  + 4.0f*cY[row+xm1]  + 6.0f*cY[row+x]  + 4.0f*cY[row+xp1]  + cY[row+xp2])  * 0.0625f;
                            tCb[row+x] = (cCb[row+xm2] + 4.0f*cCb[row+xm1] + 6.0f*cCb[row+x] + 4.0f*cCb[row+xp1] + cCb[row+xp2]) * 0.0625f;
                            tCr[row+x] = (cCr[row+xm2] + 4.0f*cCr[row+xm1] + 6.0f*cCr[row+x] + 4.0f*cCr[row+xp1] + cCr[row+xp2]) * 0.0625f;
                        }
                    }
                    float l_eff = powf(clampf(p->denoise_luma, 0.0f, 1.0f), 1.25f) * 0.68f;
                    float ls = (lvl==0)?1.0f:((lvl==1)?0.68f:((lvl==2)?0.46f:0.31f)), thy = l_eff * 0.042f * ls;
                    #pragma omp parallel for
                    for (int y = 0; y < h; y++) {
                        int ym2 = abs(y - 2*st); if (ym2 >= h) ym2 = clampi(2*h - 2 - ym2, 0, h-1);
                        int ym1 = abs(y - st);   if (ym1 >= h) ym1 = clampi(2*h - 2 - ym1, 0, h-1);
                        int yp1 = y + st;        if (yp1 >= h) yp1 = clampi(2*h - 2 - yp1, 0, h-1);
                        int yp2 = y + 2*st;      if (yp2 >= h) yp2 = clampi(2*h - 2 - yp2, 0, h-1);
                        for (int x = 0; x < w; x++) {
                            size_t i = (size_t)y * w + x;
                            float sy  = (tY[ym2*w+x]  + 4.0f*tY[ym1*w+x]  + 6.0f*tY[i]  + 4.0f*tY[yp1*w+x]  + tY[yp2*w+x])  * 0.0625f;
                            float scb = (tCb[ym2*w+x] + 4.0f*tCb[ym1*w+x] + 6.0f*tCb[i] + 4.0f*tCb[yp1*w+x] + tCb[yp2*w+x]) * 0.0625f;
                            float scr = (tCr[ym2*w+x] + 4.0f*tCr[ym1*w+x] + 6.0f*tCr[i] + 4.0f*tCr[yp1*w+x] + tCr[yp2*w+x]) * 0.0625f;
                            float dy = cY[i] - sy, dcb = cCb[i] - scb, dcr = cCr[i] - scr, ay = fabsf(dy);
                            float dy_c = (lvl >= 4) ? dy : ((ay <= thy) ? 0.0f : copysignf(ay - thy, dy));
                            if (p->denoise_luma > 0.005f && p->denoise_luma <= 0.35f && lvl <= 1 && ay > thy * 2.4f) dy_c *= (lvl == 0) ? (1.0f + p->denoise_luma * 0.25f) : (1.0f + p->denoise_luma * 0.15f);
                            float cs6 = (lvl==0)?1.0f:((lvl==1)?0.88f:((lvl==2)?0.78f:((lvl==3)?0.70f:0.65f)));
                            float shw = clampf(1.35f - Yg[i] * 1.6f, 0.35f, 1.0f);
                            float c_eff = powf(clampf(p->denoise_chroma, 0.0f, 1.0f), 1.15f) * 0.85f;
                            float b_eff = powf(clampf(p->denoise_blotches, 0.0f, 1.0f), 1.10f) * 0.95f;
                            float sh_only = clampf(0.65f - Yg[i] * 2.8f, 0.0f, 1.0f);
                            float thc = ((lvl <= 1) ? (c_eff * 0.014f * cs6) : 0.0f) + ((lvl >= 3) ? (b_eff * 0.035f * shw * sh_only) : 0.0f);
                            float dcb_c = (fabsf(dcb) <= thc) ? 0.0f : copysignf(fabsf(dcb) - thc, dcb);
                            float dcr_c = (fabsf(dcr) <= thc) ? 0.0f : copysignf(fabsf(dcr) - thc, dcr);
                            
                            aY[i] += dy_c; aCb[i] += dcb_c; aCr[i] += dcr_c;
                            cY[i] = sy; cCb[i] = scb; cCr[i] = scr;
                        }
                    }
                }
                #pragma omp parallel for
                for (size_t i = 0; i < npix; i++) {
                    float mw = dmask ? dmask[i] : 1.0f;
                    if (mw <= 0.001f) continue;
                    float yn = cY[i] + aY[i], cbn = cCb[i] + aCb[i], crn = cCr[i] + aCr[i];
                    if (p->denoise_blotches > 0.005f) { float b_eff = powf(clampf(p->denoise_blotches, 0.0f, 1.0f), 1.10f) * 0.95f; float sw = clampf(0.85f - Yg[i] * 2.5f, 0.0f, 1.0f) * b_eff * 0.06f; cbn *= (1.0f - sw); crn *= (1.0f - sw); }
                    float ar = fmaxf(0.0f, yn + 1.5748f * crn), ab = fmaxf(0.0f, yn + 1.8556f * cbn), ag = fmaxf(0.0f, (yn - 0.2126f * ar - 0.0722f * ab) / 0.7152f);
                    float ur = ar * 128.005859f, ug = ag * 128.005859f, ub = ab * 128.005859f;
                    float nr = fmaxf(0.0f, (ur*0.5f)*(ur*0.5f) - 0.375f) / 4096.0f;
                    float ng = fmaxf(0.0f, (ug*0.5f)*(ug*0.5f) - 0.375f) / 4096.0f;
                    float nb = fmaxf(0.0f, (ub*0.5f)*(ub*0.5f) - 0.375f) / 4096.0f;
                    work[i*4+0] += (nr - work[i*4+0]) * mw; work[i*4+1] += (ng - work[i*4+1]) * mw; work[i*4+2] += (nb - work[i*4+2]) * mw;
                }
            }
            free(Yg); free(aCr); free(aCb); free(aY); free(tCr); free(tCb); free(tY); free(cCr); free(cCb); free(cY);
            if (p->denoise_chroma > 0.35f && src->full_w == 0) {
                float *tc = (float*)malloc(npix * 4 * sizeof(float));
                if (tc) {
                    memcpy(tc, work, npix * 4 * sizeof(float));
                    #pragma omp parallel for
                    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                        size_t i = (size_t)y * w + x; float mw = dmask ? dmask[i] : 1.0f; if (mw <= 0.001f) continue;
                        float r0 = tc[i*4+0], g0 = tc[i*4+1], b0 = tc[i*4+2], yc = 0.2126f*r0 + 0.7152f*g0 + 0.0722f*b0, vb[9], vr[9]; int k = 0;
                        for (int dy = -1; dy <= 1; dy++) { int yy = clampi(y+dy,0,h-1); for (int dx = -1; dx <= 1; dx++) {
                            int xx = clampi(x+dx,0,w-1); const float *q = tc + ((size_t)yy*w+xx)*4; float yv = 0.2126f*q[0]+0.7152f*q[1]+0.0722f*q[2]; vb[k]=q[2]-yv; vr[k]=q[0]-yv; k++;
                        }}
                        for (int a=0;a<5;a++){int mb=a,mr=a;for(int j=a+1;j<9;j++){if(vb[j]<vb[mb])mb=j;if(vr[j]<vr[mr])mr=j;}float tb=vb[a];vb[a]=vb[mb];vb[mb]=tb;float tr=vr[a];vr[a]=vr[mr];vr[mr]=tr;}
                        float bl = clampf((p->denoise_chroma - 0.35f)*1.1f, 0.0f, 0.65f)*mw, nr = fmaxf(0.0f, yc+vr[4]), nb = fmaxf(0.0f, yc+vb[4]), ng = fmaxf(0.0f, (yc-0.2126f*nr-0.0722f*nb)/0.7152f);
                        work[i*4+0]=r0+(nr-r0)*bl; work[i*4+1]=g0+(ng-g0)*bl; work[i*4+2]=b0+(nb-b0)*bl;
                    }
                    free(tc);
                }
            }
        }
        if (p->denoise_diffuse > 0.005f) {
            float *dbuf = (float*)malloc(npix * 4 * sizeof(float));
            if (dbuf) {
                int iters = 3 + (int)(p->denoise_diffuse * 5.0f);
                float kappa = 0.015f + p->denoise_diffuse * 0.045f;
                float inv_k2 = 1.0f / (kappa * kappa);
                float lambda = 0.22f * fminf(1.0f, p->denoise_diffuse * 1.25f);
                for (int it = 0; it < iters; it++) {
                    memcpy(dbuf, work, npix * 4 * sizeof(float));
                    #pragma omp parallel for collapse(2)
                    for (int y = 1; y < h - 1; y++) {
                        for (int x = 1; x < w - 1; x++) {
                            size_t i = (size_t)y * w + x;
                            float mw = dmask ? dmask[i] : 1.0f;
                            if (mw <= 0.001f) continue;
                            const float *c0 = dbuf + i * 4;
                            const float *cn = dbuf + (i - w) * 4, *cs = dbuf + (i + w) * 4;
                            const float *cw = dbuf + (i - 1) * 4, *ce = dbuf + (i + 1) * 4;
                            float yc = 0.2126f*c0[0] + 0.7152f*c0[1] + 0.0722f*c0[2];
                            float dn = (0.2126f*cn[0] + 0.7152f*cn[1] + 0.0722f*cn[2]) - yc;
                            float ds = (0.2126f*cs[0] + 0.7152f*cs[1] + 0.0722f*cs[2]) - yc;
                            float dw = (0.2126f*cw[0] + 0.7152f*cw[1] + 0.0722f*cw[2]) - yc;
                            float de = (0.2126f*ce[0] + 0.7152f*ce[1] + 0.0722f*ce[2]) - yc;
                            float gn = expf(-(dn * dn) * inv_k2), gs = expf(-(ds * ds) * inv_k2);
                            float gw = expf(-(dw * dw) * inv_k2), ge = expf(-(de * de) * inv_k2);
                            float step = lambda * mw;
                            for (int ch = 0; ch < 3; ch++) {
                                work[i*4+ch] = c0[ch] + step * (gn*(cn[ch]-c0[ch]) + gs*(cs[ch]-c0[ch]) + gw*(cw[ch]-c0[ch]) + ge*(ce[ch]-c0[ch]));
                            }
                        }
                    }
                }
                free(dbuf);
            }
        }
        if (orig_dn && dmask) {
            #pragma omp parallel for
            for (size_t i = 0; i < npix; i++) {
                float m = dmask[i];
                work[i*4+0] = orig_dn[i*4+0] + (work[i*4+0] - orig_dn[i*4+0]) * m;
                work[i*4+1] = orig_dn[i*4+1] + (work[i*4+1] - orig_dn[i*4+1]) * m;
                work[i*4+2] = orig_dn[i*4+2] + (work[i*4+2] - orig_dn[i*4+2]) * m;
            }
        }
        free(orig_dn);
        free(dmask);
    }

}


static void apply_extra_layers_filtered_roi(const PlImageBuffer *src, float *work, int w, int h, int rx_o, int ry_o, int fw_o, int fh_o, const PlParams *p, bool linear_only);

static void run_tone_and_detail_roi(const PlImageBuffer *src, float *work, int w, int h, int rx_o, int ry_o, int fw_o, int fh_o, const PlParams *p) {
    size_t npix = (size_t)w * h;
    float ev_mul = powf(2.0f, p->exp_ev);

    float *exp_base = NULL;
    bool tone_on_gpu = pl_cl_run_tone_pipeline(work, w, h, p);
    if (!tone_on_gpu && pl_cl_is_available()) {
        float *m_exp = (p->exp_enabled && (p->exp_mask.type != 0 || p->exp_mask.param_enabled != 0 || p->exp_mask.inverted != 0)) ? build_mask_for_buf(src, work, w, h, &p->exp_mask) : NULL;
        float *m_agx = (p->agx_enabled && (p->agx_mask.type != 0 || p->agx_mask.param_enabled != 0 || p->agx_mask.inverted != 0)) ? build_mask_for_buf(src, work, w, h, &p->agx_mask) : NULL;
        float *m_cb  = (p->cb_enabled  && (p->cb_mask.type  != 0 || p->cb_mask.param_enabled  != 0 || p->cb_mask.inverted  != 0)) ? build_mask_for_buf(src, work, w, h, &p->cb_mask)  : NULL;
        bool ok1 = !p->exp_enabled || pl_cl_apply_masked_layer(work, m_exp, w, h, 1, ev_mul, p->exp_black, 0.0f, 0.0f, 0,0,0,0,0,0, 0,0,0,0,0);
        bool ok2 = !p->agx_enabled || pl_cl_apply_masked_layer(work, m_agx, w, h, 0,1,0,0,0, 1, p->agx_contrast, p->agx_white_ev, p->agx_black_ev, p->agx_punch, p->agx_shoulder, 0,0,0,0,0);
        bool ok3 = !p->cb_enabled  || pl_cl_apply_masked_layer(work, m_cb,  w, h, 0,1,0,0,0, 0,0,0,0,0,0, 1, p->cb_vibrance, p->cb_saturation, p->cb_shadows_warm, p->cb_highlights_warm);
        free(m_exp); free(m_agx); free(m_cb);
        if (ok1 && ok2 && ok3) tone_on_gpu = true;
    }
    if (!tone_on_gpu) {
        if (pl_cl_end_frame(work, w, h)) { /* sincronizovano pro CPU fallback */ }
    float *exp_base_q = NULL;
    int qw = 0, qh = 0;
    if (p->exp_enabled && (fabsf(p->exp_highlights) > 0.005f || fabsf(p->exp_shadows) > 0.005f)) {
        qw = (w + 3) / 4; qh = (h + 3) / 4;
        if (qw >= 8 && qh >= 8) {
            size_t qpix = (size_t)qw * (size_t)qh;
            exp_base_q = (float*)malloc(qpix * 4 * sizeof(float));
            float *tmp_q = (float*)malloc(qpix * 4 * sizeof(float));
            if (exp_base_q && tmp_q) {
                #pragma omp parallel for collapse(2)
                for (int y = 0; y < qh; y++) {
                    for (int x = 0; x < qw; x++) {
                        int sx = (x * 4 < w) ? (x * 4) : (w - 1);
                        int sy = (y * 4 < h) ? (y * 4) : (h - 1);
                        const float *sp = work + ((size_t)sy * (size_t)w + (size_t)sx) * 4;
                        float *dp = exp_base_q + ((size_t)y * (size_t)qw + (size_t)x) * 4;
                        dp[0] = sp[0]; dp[1] = sp[1]; dp[2] = sp[2]; dp[3] = 1.0f;
                    }
                }
                int rad = (int)clampf((float)qw * 0.045f, 3.0f, 45.0f);
                box_blur_rgb(exp_base_q, exp_base_q, tmp_q, qw, qh, rad);
                box_blur_rgb(exp_base_q, exp_base_q, tmp_q, qw, qh, rad / 2 > 1 ? rad / 2 : 1);
            }
            free(tmp_q);
        }
    }
    #pragma omp parallel for
    for (size_t i = 0; i < npix; i++) {
        int x = (int)(i % w), y = (int)(i / w);
        float *px = work + i * 4;
        float r = *(px + 0), g = *(px + 1), b = *(px + 2);
        float luma = 0.2126f * r + 0.7152f * g + 0.0722f * b;

        if (p->exp_enabled) {
            float mw = eval_mask_buf(src, &p->exp_mask, (float)(rx_o + x) / (fw_o > 0 ? fw_o : w), (float)(ry_o + y) / (fh_o > 0 ? fh_o : h), (fw_o > 0 ? fw_o : w), (fh_o > 0 ? fh_o : h), *(px + 0), *(px + 1), *(px + 2));
            if (mw > 0.001f) {
                float er = fmaxf(0.0f, (r - p->exp_black) * ev_mul);
                float eg = fmaxf(0.0f, (g - p->exp_black) * ev_mul);
                float eb = fmaxf(0.0f, (b - p->exp_black) * ev_mul);

                float ref_l = 0.2126f * er + 0.7152f * eg + 0.0722f * eb;
                if (exp_base_q) {
                    int qx = (x / 4 < qw) ? (x / 4) : (qw - 1);
                    int qy = (y / 4 < qh) ? (y / 4) : (qh - 1);
                    const float *bp = exp_base_q + ((size_t)qy * (size_t)qw + (size_t)qx) * 4;
                    float bl = 0.2126f * *(bp + 0) + 0.7152f * *(bp + 1) + 0.0722f * *(bp + 2);
                    ref_l = fmaxf(0.0f, (bl - p->exp_black) * ev_mul);
                }

                /* Hladka S-vaha ve svetlech a logaritmicka vaha ve stinech */
                float hi_t = clampf((ref_l - 0.22f) / 1.85f, 0.0f, 1.0f);
                float hi_w = hi_t * hi_t * (3.0f - 2.0f * hi_t);
                float sh_t = clampf((0.44f - ref_l) / 0.44f, 0.0f, 1.0f);
                float sh_w = sh_t * sh_t * (3.0f - 2.0f * sh_t);

                float adj = powf(2.0f, p->exp_highlights * hi_w * 1.25f + p->exp_shadows * sh_w * 1.25f);
                er *= adj; eg *= adj; eb *= adj;

                r = r * (1.0f - mw) + er * mw;
                g = g * (1.0f - mw) + eg * mw;
                b = b * (1.0f - mw) + eb * mw;
            }
        }

        *(px + 0) = r; *(px + 1) = g; *(px + 2) = b;
    }
    free(exp_base_q);

    if (p->agx_enabled) {
        #pragma omp parallel for
        for (size_t i = 0; i < npix; i++) {
            int x = (int)(i % w), y = (int)(i / w);
            float *px = work + i * 4;
            float r = *(px + 0), g = *(px + 1), b = *(px + 2);
            float mw = eval_mask_buf(src, &p->agx_mask, (float)(rx_o + x) / (fw_o > 0 ? fw_o : w), (float)(ry_o + y) / (fh_o > 0 ? fh_o : h), (fw_o > 0 ? fw_o : w), (fh_o > 0 ? fh_o : h), r, g, b);
            if (mw > 0.001f) {
                pl_eval_tone_pixel_shared(px + 0, px + 1, px + 2, mw, 0,1,0,0,0, 1, p->agx_contrast, p->agx_white_ev, p->agx_black_ev, p->agx_punch, p->agx_shoulder, 0,0,0,0,0);
            }
        }
    }

    if (p->cb_enabled) {
        #pragma omp parallel for
        for (size_t i = 0; i < npix; i++) {
            int x = (int)(i % w), y = (int)(i / w);
            float *px = work + i * 4;
            float luma = 0.2126f * *(px + 0) + 0.7152f * *(px + 1) + 0.0722f * *(px + 2);
            float mw = eval_mask_buf(src, &p->cb_mask, (float)(rx_o + x) / (fw_o > 0 ? fw_o : w), (float)(ry_o + y) / (fh_o > 0 ? fh_o : h), (fw_o > 0 ? fw_o : w), (fh_o > 0 ? fh_o : h), *(px + 0), *(px + 1), *(px + 2));
            if (mw <= 0.001f) continue;
            pl_eval_tone_pixel_shared(px + 0, px + 1, px + 2, mw, 0,1,0,0,0, 0,0,0,0,0,0, 1, p->cb_vibrance, p->cb_saturation, p->cb_shadows_warm, p->cb_highlights_warm);
        }
    }

    }
    if (p->lc_enabled && fabsf(p->lc_amount) > 0.005f && p->ai_denoise_strength > -2.5f) {
        int rad = (int)clampf(p->lc_radius * ((float)w / 1400.0f), 4.0f, 180.0f);
        bool hm_lc = (p->lc_mask.type != 0 || p->lc_mask.param_enabled != 0);
        float *mm_lc = (hm_lc && pl_cl_is_available()) ? build_mask_for_buf(src, work, w, h, &p->lc_mask) : NULL;
        bool ok_lc = pl_cl_is_available() && pl_cl_run_spatial_filter(work, mm_lc, w, h, 2, rad, p->lc_amount, p->lc_radius, 0.0f);
        if (mm_lc) free(mm_lc);
        if (!ok_lc) {
        float *blur = (float*)malloc(npix * 4 * sizeof(float));
        float *tmp = (float*)malloc(npix * 4 * sizeof(float));
        if (blur && tmp) {
            box_blur_rgb(work, blur, tmp, w, h, rad);
            box_blur_rgb(blur, blur, tmp, w, h, rad / 2 > 1 ? rad / 2 : 1);
            #pragma omp parallel for
            for (size_t i = 0; i < npix; i++) {
                int x = (int)(i % w), y = (int)(i / w);
                float *px = work + i * 4;
                const float *bl = blur + i * 4;
                float r = *(px + 0), g = *(px + 1), b = *(px + 2);
                float luma = 0.2126f * r + 0.7152f * g + 0.0722f * b;
                float mw = eval_mask_buf(src, &p->lc_mask, (float)(rx_o + x) / (fw_o > 0 ? fw_o : w), (float)(ry_o + y) / (fh_o > 0 ? fh_o : h), (fw_o > 0 ? fw_o : w), (fh_o > 0 ? fh_o : h), *(px + 0), *(px + 1), *(px + 2));
                if (mw <= 0.001f) continue;

                if (p->lc_amount < 0.0f) {
                    float diff_p = fabsf(sqrtf(fmaxf(r, 0.0f)) - sqrtf(fmaxf(bl[0], 0.0f))) + fabsf(sqrtf(fmaxf(g, 0.0f)) - sqrtf(fmaxf(bl[1], 0.0f))) + fabsf(sqrtf(fmaxf(b, 0.0f)) - sqrtf(fmaxf(bl[2], 0.0f)));
                    float edge_keep = 1.0f / (1.0f + (diff_p * diff_p) * 18.0f);
                    float bld = 0.82f * (1.0f - expf(p->lc_amount * 0.85f)) * edge_keep * mw;
                    *(px + 0) = clampf(r + (*(bl + 0) - r) * bld, 0.0f, 1.0f);
                    *(px + 1) = clampf(g + (*(bl + 1) - g) * bld, 0.0f, 1.0f);
                    *(px + 2) = clampf(b + (*(bl + 2) - b) * bld, 0.0f, 1.0f);
                } else {
                    if (luma <= 0.004f) continue;
                    float bl_l = 0.2126f * *(bl + 0) + 0.7152f * *(bl + 1) + 0.0722f * *(bl + 2);
                    float pl = sqrtf(luma), pbl = sqrtf(fmaxf(bl_l, 0.0f));
                    float pdiff = pl - pbl;
                    float edge_suppress = 1.0f / (1.0f + (pdiff * pdiff) * 14.0f);
                    float hg = clampf(1.0f - fmaxf(luma, bl_l) * 1.10f, 0.0f, 1.0f);
                    float tone_guard = 4.0f * pl * (1.0f - pl);
                    float soft_diff = tanhf(pdiff * 2.6f) * 0.14f * edge_suppress * hg;
                    float npl = clampf(pl + soft_diff * (p->lc_amount * 1.15f) * (0.35f + 0.65f * tone_guard) * mw, 0.0f, 1.0f);
                    float target_l = npl * npl;
                    float gain = clampf(target_l / luma, 0.50f, 2.0f);
                    *(px + 0) = clampf(r * gain, 0.0f, 1.0f);
                    *(px + 1) = clampf(g * gain, 0.0f, 1.0f);
                    *(px + 2) = clampf(b * gain, 0.0f, 1.0f);
                }
            }
        }
        free(tmp);
        free(blur);
        }
    }

    if (p->sharp_enabled && p->sharp_amount > 0.005f && p->ai_denoise_strength > -2.5f) {
        int rad = (int)clampf(p->sharp_radius * ((float)w / 1400.0f), 1.0f, 16.0f);
        bool hm_sh = (p->sharp_mask.type != 0 || p->sharp_mask.param_enabled != 0);
        float *mm_sh = (hm_sh && pl_cl_is_available()) ? build_mask_for_buf(src, work, w, h, &p->sharp_mask) : NULL;
        bool ok_sh = pl_cl_is_available() && pl_cl_run_spatial_filter(work, mm_sh, w, h, 3, rad, p->sharp_amount, p->sharp_radius, p->sharp_threshold);
        if (mm_sh) free(mm_sh);
        if (!ok_sh) {
        float *src_copy = (float*)malloc(npix * 4 * sizeof(float));
        if (src_copy) {
            memcpy(src_copy, work, npix * 4 * sizeof(float));
            int rad_b = (w > 2400) ? 1 : clampi((int)roundf(p->sharp_radius * 1.3f), 1, 2);
            float inv_2s2 = 1.0f / (2.0f * fmaxf(0.4f, p->sharp_radius * p->sharp_radius));
            #pragma omp parallel for
            for (size_t i = 0; i < npix; i++) {
                int x = (int)(i % w), y = (int)(i / w);
                float *px = work + i * 4;
                float r = *(px + 0), g = *(px + 1), b = *(px + 2);
                float luma = 0.2126f * r + 0.7152f * g + 0.0722f * b;
                if (luma <= 1e-6f) continue;
                float mw = eval_mask_buf(src, &p->sharp_mask, (float)(rx_o + x) / (fw_o > 0 ? fw_o : w), (float)(ry_o + y) / (fh_o > 0 ? fh_o : h), (fw_o > 0 ? fw_o : w), (fh_o > 0 ? fh_o : h), r, g, b);
                if (mw <= 0.001f) continue;
                float sum_l = luma * 2.5f, sum_w = 2.5f;
                for (int dy = -rad_b; dy <= rad_b; dy++) {
                    int yy = clampi(y + dy, 0, h - 1);
                    for (int dx = -rad_b; dx <= rad_b; dx++) {
                        if (dx == 0 && dy == 0) continue;
                        int xx = clampi(x + dx, 0, w - 1);
                        const float *nb = src_copy + ((size_t)yy * w + xx) * 4;
                        float nl = 0.2126f * nb[0] + 0.7152f * nb[1] + 0.0722f * nb[2];
                        float dl = nl - luma;
                        float wt = expf(-(float)(dx*dx + dy*dy) * inv_2s2 - (dl * dl) * 24.0f);
                        sum_l += nl * wt; sum_w += wt;
                    }
                }
                float bilat_l = sum_l / sum_w;
                float diff = luma - bilat_l, adiff = fabsf(diff), thr = fmaxf(0.0015f, p->sharp_threshold * 0.5f);
                float res_comp = (w <= 3600) ? 0.68f : 1.0f;
                float sg = ((adiff * adiff) / (adiff * adiff + thr * thr)) * res_comp;
                float target_l = clampf(luma + diff * sg * p->sharp_amount * 4.80f * mw, luma * 0.82f, fminf(1.0f, luma * 1.42f + 0.025f));
                float gain = target_l / luma;
                *(px + 0) = clampf(r * gain, 0.0f, 1.0f); *(px + 1) = clampf(g * gain, 0.0f, 1.0f); *(px + 2) = clampf(b * gain, 0.0f, 1.0f);
            }
            free(src_copy);
        }
        }
    }
}

static void apply_extra_layers_filtered_roi(const PlImageBuffer *src, float *work, int w, int h, int rx_o, int ry_o, int fw_o, int fh_o, const PlParams *p, bool linear_only) {
    if (!p || p->extra_count <= 0) return;
    size_t npix = (size_t)w * h;
    int count = p->extra_count < PL_MAX_EXTRA_LAYERS ? p->extra_count : PL_MAX_EXTRA_LAYERS;

    for (int idx = 0; idx < count; idx++) {
        const PlExtraLayer *L = p->extra_layers + idx;
        if (!L->enabled) continue;
        bool is_lin = (L->kind == PL_LAYER_EXPOSURE || L->kind == PL_LAYER_DENOISE);
        if (linear_only != is_lin) continue;
        if (L->kind == PL_LAYER_EXPOSURE && fabsf(L->p1) < 1e-4f && fabsf(L->p2) < 1e-4f && fabsf(L->p3) < 1e-4f && fabsf(L->p4) < 1e-5f) continue;
        if (L->kind == PL_LAYER_COLOR_BALANCE && fabsf(L->p1) < 1e-4f && fabsf(L->p2) < 1e-4f && fabsf(L->p3) < 1e-4f && fabsf(L->p4) < 1e-4f) continue;
        bool has_m = (L->mask.type != 0 || L->mask.param_enabled != 0 || L->mask.inverted != 0);
        float *l_bmap = ((has_m && (L->mask.mask_blur > 0.5f || L->kind == PL_LAYER_LOCAL_CONTRAST || L->kind == PL_LAYER_SHARPEN || L->kind == PL_LAYER_DENOISE)) ? build_mask_for_buf(src, work, w, h, &L->mask) : NULL);
        if (has_m && !l_bmap) {
            l_bmap = (float*)malloc(npix * sizeof(float));
            if (l_bmap) {
                #pragma omp parallel for
                for (size_t i = 0; i < npix; i++) {
                    int x = (int)(i % w), y = (int)(i / w);
                    const float *px = work + i * 4;
                    *(l_bmap + i) = eval_mask_buf(src, &L->mask, (float)(rx_o + x) / (fw_o > 0 ? fw_o : w), (float)(ry_o + y) / (fh_o > 0 ? fh_o : h), (fw_o > 0 ? fw_o : w), (fh_o > 0 ? fh_o : h), *(px + 0), *(px + 1), *(px + 2));
                }
            }
        }

        if (pl_cl_is_available() && (L->kind == PL_LAYER_EXPOSURE || L->kind == PL_LAYER_AGX || L->kind == PL_LAYER_COLOR_BALANCE)) {
            bool ok_gpu = false;
            if (L->kind == PL_LAYER_EXPOSURE) {
                ok_gpu = pl_cl_apply_masked_layer(work, l_bmap, w, h, 1, powf(2.0f, L->p1), L->p4, L->p2, L->p3, 0, 0,0,0,0,0, 0, 0,0,0,0);
            } else if (L->kind == PL_LAYER_AGX) {
                ok_gpu = pl_cl_apply_masked_layer(work, l_bmap, w, h, 0, 1,0,0,0, 1, L->p1, L->p2, L->p3, L->p4, p->agx_shoulder, 0, 0,0,0,0);
            } else if (L->kind == PL_LAYER_COLOR_BALANCE) {
                ok_gpu = pl_cl_apply_masked_layer(work, l_bmap, w, h, 0, 1,0,0,0, 0, 0,0,0,0,0, 1, L->p1, L->p2, L->p3, L->p4);
            }
            if (ok_gpu) { if (l_bmap) free(l_bmap); continue; }
        }

        if (L->kind == PL_LAYER_EXPOSURE) {
            float ev_mul = powf(2.0f, L->p1);
            #pragma omp parallel for
            for (size_t i = 0; i < npix; i++) {
                int x = (int)(i % w), y = (int)(i / w);
                float *px = work + i * 4;
                float r = *(px + 0), g = *(px + 1), b = *(px + 2);
                float luma = 0.2126f * r + 0.7152f * g + 0.0722f * b;
                float mw = (l_bmap ? (*(l_bmap + i)) : eval_mask_buf(src, &L->mask, (float)(rx_o + x) / (fw_o > 0 ? fw_o : w), (float)(ry_o + y) / (fh_o > 0 ? fh_o : h), (fw_o > 0 ? fw_o : w), (fh_o > 0 ? fh_o : h), *(px + 0), *(px + 1), *(px + 2)));
                if (mw <= 0.001f) continue;

                float er = fmaxf(0.0f, (r - L->p4) * ev_mul);
                float eg = fmaxf(0.0f, (g - L->p4) * ev_mul);
                float eb = fmaxf(0.0f, (b - L->p4) * ev_mul);
                float el = 0.2126f * er + 0.7152f * eg + 0.0722f * eb;
                float hi_w = clampf((el - 0.5f) / 1.5f, 0.0f, 1.0f);
                float sh_w = clampf((0.35f - el) / 0.35f, 0.0f, 1.0f);
                float adj = powf(2.0f, L->p2 * hi_w * 1.2f + L->p3 * sh_w * 1.2f);
                er *= adj; eg *= adj; eb *= adj;

                *(px + 0) = r * (1.0f - mw) + er * mw;
                *(px + 1) = g * (1.0f - mw) + eg * mw;
                *(px + 2) = b * (1.0f - mw) + eb * mw;
            }
        } else if (L->kind == PL_LAYER_AGX) {
            PlParams tmp_p = *p;
            tmp_p.agx_contrast = L->p1;
            tmp_p.agx_white_ev = L->p2;
            tmp_p.agx_black_ev = L->p3;
            tmp_p.agx_punch = L->p4;
            #pragma omp parallel for
            for (size_t i = 0; i < npix; i++) {
                int x = (int)(i % w), y = (int)(i / w);
                float *px = work + i * 4;
                float r = *(px + 0), g = *(px + 1), b = *(px + 2);
                float luma = 0.2126f * r + 0.7152f * g + 0.0722f * b;
                float mw = (l_bmap ? (*(l_bmap + i)) : eval_mask_buf(src, &L->mask, (float)(rx_o + x) / (fw_o > 0 ? fw_o : w), (float)(ry_o + y) / (fh_o > 0 ? fh_o : h), (fw_o > 0 ? fw_o : w), (fh_o > 0 ? fh_o : h), *(px + 0), *(px + 1), *(px + 2)));
                if (mw <= 0.001f) continue;
                pl_eval_tone_pixel_shared(px + 0, px + 1, px + 2, mw, 0,1,0,0,0, 1, L->p1, L->p2, L->p3, L->p4, p->agx_shoulder, 0,0,0,0,0);
            }
        } else if (L->kind == PL_LAYER_LOCAL_CONTRAST && fabsf(L->p1) > 0.005f) {
            int rad_g = (int)clampf(L->p2 * ((float)w / 1800.0f), 2.0f, 60.0f);
            if (pl_cl_is_available() && pl_cl_run_spatial_filter(work, l_bmap, w, h, 2, rad_g, L->p1, L->p2, 0.0f)) { if (l_bmap) free(l_bmap); continue; }
            int rad = (int)clampf(L->p2 * ((float)w / 1800.0f), 2.0f, 60.0f);
            float *blur = (float*)malloc(npix * 4 * sizeof(float));
            float *tmp = (float*)malloc(npix * 4 * sizeof(float));
            if (!blur || !tmp) { free(blur); free(tmp); if (l_bmap) free(l_bmap); continue; }
            box_blur_rgb(work, blur, tmp, w, h, rad);
            box_blur_rgb(blur, blur, tmp, w, h, rad / 2 > 1 ? rad / 2 : 1);
            #pragma omp parallel for
            for (size_t i = 0; i < npix; i++) {
                int x = (int)(i % w), y = (int)(i / w);
                float *px = work + i * 4;
                const float *bl = blur + i * 4;
                float luma = 0.2126f * *(px + 0) + 0.7152f * *(px + 1) + 0.0722f * *(px + 2);
                float mw = (l_bmap ? (*(l_bmap + i)) : eval_mask_buf(src, &L->mask, (float)(rx_o + x) / (fw_o > 0 ? fw_o : w), (float)(ry_o + y) / (fh_o > 0 ? fh_o : h), (fw_o > 0 ? fw_o : w), (fh_o > 0 ? fh_o : h), *(px + 0), *(px + 1), *(px + 2)));
                if (mw <= 0.001f) continue;
                if (L->p1 < 0.0f) {
                    float blend = (-L->p1) * 0.65f * mw;
                    *(px + 0) = clampf(*(px + 0) + (*(bl + 0) - *(px + 0)) * blend, 0.0f, 1.0f);
                    *(px + 1) = clampf(*(px + 1) + (*(bl + 1) - *(px + 1)) * blend, 0.0f, 1.0f);
                    *(px + 2) = clampf(*(px + 2) + (*(bl + 2) - *(px + 2)) * blend, 0.0f, 1.0f);
                } else if (luma > 0.008f) {
                    float bl_l = 0.2126f * *(bl + 0) + 0.7152f * *(bl + 1) + 0.0722f * *(bl + 2);
                    float diff = luma - bl_l;
                    float edge_suppress = expf(-(diff * diff) * 110.0f);
                    float hg = clampf(1.0f - fmaxf(luma, bl_l) * 1.15f, 0.0f, 1.0f);
                    float tone_guard = 4.0f * luma * (1.0f - luma);
                    float soft_diff = tanhf(diff * 3.5f) * 0.11f * edge_suppress * hg;
                    float delta = soft_diff * (L->p1 * 1.35f) * (0.35f + 0.65f * tone_guard);
                    float target_l = clampf(luma + delta * mw, luma * 0.45f, fminf(1.0f, luma * 2.0f + 0.04f));
                    float gain = clampf(target_l / luma, 0.45f, 2.2f);
                    *(px + 0) = clampf(*(px + 0) * gain, 0.0f, 1.0f);
                    *(px + 1) = clampf(*(px + 1) * gain, 0.0f, 1.0f);
                    *(px + 2) = clampf(*(px + 2) * gain, 0.0f, 1.0f);
                }
            }
            free(tmp); free(blur);
        } else if (L->kind == PL_LAYER_COLOR_BALANCE) {
            #pragma omp parallel for
            for (size_t i = 0; i < npix; i++) {
                int x = (int)(i % w), y = (int)(i / w);
                float *px = work + i * 4;
                float luma = 0.2126f * *(px + 0) + 0.7152f * *(px + 1) + 0.0722f * *(px + 2);
                float mw = (l_bmap ? (*(l_bmap + i)) : eval_mask_buf(src, &L->mask, (float)(rx_o + x) / (fw_o > 0 ? fw_o : w), (float)(ry_o + y) / (fh_o > 0 ? fh_o : h), (fw_o > 0 ? fw_o : w), (fh_o > 0 ? fh_o : h), *(px + 0), *(px + 1), *(px + 2)));
                if (mw <= 0.001f) continue;
                pl_eval_tone_pixel_shared(px + 0, px + 1, px + 2, mw, 0,1,0,0,0, 0,0,0,0,0,0, 1, L->p1, L->p2, L->p3, L->p4);
            }
        } else if (L->kind == PL_LAYER_DENOISE) {
            int rad_g = (int)clampf(1.0f + L->p1 * 4.0f, 1.0f, 5.0f); float ls_g = 0.012f + L->p1 * 0.055f;
            if (pl_cl_is_available() && pl_cl_run_spatial_filter(work, l_bmap, w, h, 1, rad_g, L->p1, L->p2, 1.0f / (ls_g * ls_g))) { if (l_bmap) free(l_bmap); continue; }
            int rad = (int)clampf(1.0f + L->p1 * 4.0f, 1.0f, 5.0f);
            float *blur = (float*)malloc(npix * 4 * sizeof(float));
            float *tmp = (float*)malloc(npix * 4 * sizeof(float));
            if (blur && tmp) {
                box_blur_rgb(work, blur, tmp, w, h, rad);
            box_blur_rgb(blur, blur, tmp, w, h, rad / 2 > 1 ? rad / 2 : 1);
                #pragma omp parallel for
                for (size_t i = 0; i < npix; i++) {
                    int x = (int)(i % w), y = (int)(i / w);
                    float *px = work + i * 4;
                    const float *bp = blur + i * 4;
                    float luma = 0.2126f * *(px + 0) + 0.7152f * *(px + 1) + 0.0722f * *(px + 2);
                    float mw = (l_bmap ? (*(l_bmap + i)) : eval_mask_buf(src, &L->mask, (float)(rx_o + x) / (fw_o > 0 ? fw_o : w), (float)(ry_o + y) / (fh_o > 0 ? fh_o : h), (fw_o > 0 ? fw_o : w), (fh_o > 0 ? fh_o : h), *(px + 0), *(px + 1), *(px + 2)));
                    if (mw <= 0.001f) continue;
                    float bl = 0.2126f * *(bp + 0) + 0.7152f * *(bp + 1) + 0.0722f * *(bp + 2);
                    float dl = luma + (bl - luma) * L->p1;
                    float scale = (luma > 1e-5f) ? (dl / luma) : 1.0f;
                    float nr = *(bp + 0) + (*(px + 0) * scale - *(bp + 0)) * (1.0f - L->p2);
                    float ng = *(bp + 1) + (*(px + 1) * scale - *(bp + 1)) * (1.0f - L->p2);
                    float nb = *(bp + 2) + (*(px + 2) * scale - *(bp + 2)) * (1.0f - L->p2);
                    *(px + 0) = *(px + 0) * (1.0f - mw) + nr * mw;
                    *(px + 1) = *(px + 1) * (1.0f - mw) + ng * mw;
                    *(px + 2) = *(px + 2) * (1.0f - mw) + nb * mw;
                }
            }
            free(blur); free(tmp);
        } else if (L->kind == PL_LAYER_SHARPEN && L->p1 > 0.005f) {
            int rad_g = (int)clampf(L->p2, 1.0f, 6.0f);
            if (pl_cl_is_available() && pl_cl_run_spatial_filter(work, l_bmap, w, h, 3, rad_g, L->p1, L->p2, L->p3)) { if (l_bmap) free(l_bmap); continue; }
            int rad = (int)clampf(L->p2, 1.0f, 6.0f);
            float *blur = (float*)malloc(npix * 4 * sizeof(float));
            float *tmp = (float*)malloc(npix * 4 * sizeof(float));
            if (!blur || !tmp) { free(blur); free(tmp); if (l_bmap) free(l_bmap); continue; }
            box_blur_rgb(work, blur, tmp, w, h, rad);
            box_blur_rgb(blur, blur, tmp, w, h, rad / 2 > 1 ? rad / 2 : 1);
            #pragma omp parallel for
            for (size_t i = 0; i < npix; i++) {
                int x = (int)(i % w), y = (int)(i / w);
                float *px = work + i * 4;
                const float *bl = blur + i * 4;
                float luma = 0.2126f * *(px + 0) + 0.7152f * *(px + 1) + 0.0722f * *(px + 2);
                float mw = (l_bmap ? (*(l_bmap + i)) : eval_mask_buf(src, &L->mask, (float)(rx_o + x) / (fw_o > 0 ? fw_o : w), (float)(ry_o + y) / (fh_o > 0 ? fh_o : h), (fw_o > 0 ? fw_o : w), (fh_o > 0 ? fh_o : h), *(px + 0), *(px + 1), *(px + 2)));
                if (mw <= 0.001f) continue;
                float bl_l = 0.2126f * *(bl + 0) + 0.7152f * *(bl + 1) + 0.0722f * *(bl + 2);
                float diff = luma - bl_l;
                if (fabsf(diff) > L->p3) {
                    float delta = diff * L->p1 * 1.35f * mw;
                    *(px + 0) = clampf(*(px + 0) + delta, 0.0f, 1.0f);
                    *(px + 1) = clampf(*(px + 1) + delta, 0.0f, 1.0f);
                    *(px + 2) = clampf(*(px + 2) + delta, 0.0f, 1.0f);
                }
            }
            free(tmp); free(blur);
        }
        if (l_bmap) free(l_bmap);
    }
}


void pl_preview_mask_overlay(const PlImageBuffer *src, const PlModuleMask *m, const PlParams *params, uint8_t *bgra, int w, int h) {
    if (!m || !bgra || w <= 0 || h <= 0) return;
    if (m->type == PL_MASK_NONE && !m->param_enabled && !m->inverted) return;
    bool bk = (src && src->has_baked_geom);
    float cx0 = bk ? src->bake_cx0 : ((params && params->crop_enabled) ? clampf(params->crop_x, 0.0f, 0.95f) : 0.0f);
    float cy0 = bk ? src->bake_cy0 : ((params && params->crop_enabled) ? clampf(params->crop_y, 0.0f, 0.95f) : 0.0f);
    float cw = bk ? src->bake_cw : ((params && params->crop_enabled) ? clampf(params->crop_w, 0.05f, 1.0f - cx0) : 1.0f);
    float ch = bk ? src->bake_ch : ((params && params->crop_enabled) ? clampf(params->crop_h, 0.05f, 1.0f - cy0) : 1.0f);
    int fw = (int)roundf((float)w / cw), fh = (int)roundf((float)h / ch);
    float b_rot = bk ? src->bake_rot : (params ? params->rotate_deg : 0.0f);
    float b_pv = bk ? src->bake_pv : (params ? params->persp_v : 0.0f);
    float b_ph = bk ? src->bake_ph : (params ? params->persp_h : 0.0f);
    bool has_geom = bk ? (fabsf(b_rot) > 0.01f || fabsf(b_pv) > 0.001f || fabsf(b_ph) > 0.001f)
                       : (params && params->geom_enabled && (fabsf(b_rot) > 0.01f || fabsf(b_pv) > 0.001f || fabsf(b_ph) > 0.001f));
    if (0 && !bk && !has_geom && (size_t)w * (size_t)h > 1200000ULL && src && src->rgba && src->width > 0 && src->height > 0) {
        int hw = w / 2, hh = h / 2;
        bool needs_rgb = (m->param_enabled != 0 || m->type == PL_MASK_LUMA_RANGE);
        float *half_rgba = needs_rgb ? (float*)malloc((size_t)hw * (size_t)hh * 4 * sizeof(float)) : NULL;
        if (!needs_rgb || half_rgba) {
            if (needs_rgb && half_rgba) {
                int sw = src->width, sh = src->height;
                float wb_r = 1.0f, wb_g = 1.0f, wb_b = 1.0f;
                if (params && params->wb_enabled) {
                    float ms = (1000000.0f / 5500.0f) - (1000000.0f / clampf(params->wb_temp, 1400.0f, 12000.0f));
                    wb_r = clampf(powf(2.0f, ms / 135.0f), 0.05f, 16.0f); wb_b = clampf(powf(2.0f, -ms / 135.0f), 0.05f, 16.0f); wb_g = clampf(powf(2.0f, -params->wb_tint * 0.45f), 0.12f, 3.5f);
                }
                #pragma omp parallel for collapse(2)
                for (int y = 0; y < hh; y++) for (int x = 0; x < hw; x++) {
                    float nx = cx0 + ((float)x + 0.5f) / (float)hw * cw, ny = cy0 + ((float)y + 0.5f) / (float)hh * ch;
                    int sx = (int)clampf(nx * (float)(sw - 1) + 0.5f, 0.0f, (float)(sw - 1)), sy = (int)clampf(ny * (float)(sh - 1) + 0.5f, 0.0f, (float)(sh - 1));
                    const float *sp = src->rgba + ((size_t)sy * (size_t)sw + (size_t)sx) * 4; float *o = half_rgba + ((size_t)y * (size_t)hw + (size_t)x) * 4;
                    o[0] = sp[0] * wb_r; o[1] = sp[1] * wb_g; o[2] = sp[2] * wb_b; o[3] = 1.0f;
                }
            }
            float *hmap = pl_build_blurred_mask_roi(half_rgba, hw, hh, (int)roundf(cx0 * (fw/2)), (int)roundf(cy0 * (fh/2)), fw/2, fh/2, m);
            free(half_rgba);
            if (hmap) {
                #pragma omp parallel for collapse(2)
                for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                    float a = hmap[(size_t)((y/2 < hh) ? y/2 : hh-1) * hw + ((x/2 < hw) ? x/2 : hw-1)] * 0.60f;
                    if (a > 0.01f) { uint8_t *p = bgra + ((size_t)y * w + x) * 4; p[0] = (uint8_t)(p[0]*(1.0f-a)+25.0f*a); p[1] = (uint8_t)(p[1]*(1.0f-a)+215.0f*a); p[2] = (uint8_t)(p[2]*(1.0f-a)+255.0f*a); }
                }
                free(hmap);
            }
            return;
        }
    }
    if (bk) {
        int sw = src->width, sh = src->height;
        int ow_full = src->bake_orig_w > 0 ? src->bake_orig_w : fw;
        int oh_full = src->bake_orig_h > 0 ? src->bake_orig_h : fh;
        float rad = has_geom ? (b_rot * (float)M_PI / 180.0f) : 0.0f;
        float cos_a = cosf(rad), sin_a = sinf(rad);
        float pv = has_geom ? b_pv * 0.35f : 0.0f, ph = has_geom ? b_ph * 0.35f : 0.0f;
        float asp = (float)ow_full / (float)oh_full;
        float auto_zoom = has_geom ? fmaxf(1.0f, fmaxf(fabsf(cos_a) + fabsf(sin_a) / asp, fabsf(cos_a) + fabsf(sin_a) * asp) * (1.0f + (fabsf(pv) + fabsf(ph)) * 0.45f)) : 1.0f;
        float *bmap = (float*)malloc((size_t)w * (size_t)h * sizeof(float));
        if (!bmap) return;
        int step_s = ((size_t)w * (size_t)h > 250000ULL && w >= 64 && h >= 64) ? 2 : 1;
        int gw = (w + step_s - 1) / step_s, gh = (h + step_s - 1) / step_s;
        float *gmap = (float*)malloc((size_t)gw * (size_t)gh * sizeof(float));
        if (!gmap) { free(bmap); return; }
        #pragma omp parallel for collapse(2)
        for (int gy = 0; gy < gh; gy++) for (int gx = 0; gx < gw; gx++) {
            int x = gx * step_s < w ? gx * step_s : w - 1;
            int y = gy * step_s < h ? gy * step_s : h - 1;
            float nx = cx0 + ((float)x + 0.5f) / (float)w * cw, ny = cy0 + ((float)y + 0.5f) / (float)h * ch;
            float dx = (nx - 0.5f) / auto_zoom, dy = (ny - 0.5f) / auto_zoom;
            float denom = fmaxf(0.25f, 1.0f + pv * dy + ph * dx);
            dx /= denom; dy /= denom;
            float rx = 0.5f + (dx * cos_a - dy * sin_a * ((float)oh_full / (float)ow_full));
            float ry = 0.5f + (dx * sin_a * ((float)ow_full / (float)oh_full) + dy * cos_a);
            int sx = clampi((int)(((float)x / (float)w) * (sw - 1) + 0.5f), 0, sw - 1);
            int sy = clampi((int)(((float)y / (float)h) * (sh - 1) + 0.5f), 0, sh - 1);
            const float *sp = src->rgba + ((size_t)sy * sw + sx) * 4;
            gmap[(size_t)gy * gw + gx] = pl_eval_mask_pixel(m, rx, ry, ow_full, oh_full, sp[0], sp[1], sp[2]);
        }
        if (step_s == 1) {
            memcpy(bmap, gmap, (size_t)w * (size_t)h * sizeof(float));
        } else {
            #pragma omp parallel for collapse(2)
            for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                float fx = (float)x * 0.5f, fy = (float)y * 0.5f;
                int x0 = (int)fx, y0 = (int)fy;
                int x1 = x0 + 1 < gw ? x0 + 1 : x0, y1 = y0 + 1 < gh ? y0 + 1 : y0;
                float wx = fx - (float)x0, wy = fy - (float)y0;
                float v0 = gmap[(size_t)y0 * gw + x0] * (1.0f - wx) + gmap[(size_t)y0 * gw + x1] * wx;
                float v1 = gmap[(size_t)y1 * gw + x0] * (1.0f - wx) + gmap[(size_t)y1 * gw + x1] * wx;
                bmap[(size_t)y * w + x] = v0 * (1.0f - wy) + v1 * wy;
            }
        }
        free(gmap);
        if (m->mask_blur > 0.0005f) {
            float sigma = m->mask_blur * (float)(w > h ? w : h) * 0.12f;
            if (sigma > 0.4f) {
                int rad_b = clampi((int)ceilf(sigma * 2.5f), 1, 96);
                float *tmp_b = (float*)malloc((size_t)w * (size_t)h * sizeof(float));
                float *ker = (float*)malloc((size_t)(2 * rad_b + 1) * sizeof(float));
                if (tmp_b && ker) {
                    float ksum = 0.0f;
                    for (int k = -rad_b; k <= rad_b; k++) { ker[k + rad_b] = expf(-0.5f * (float)(k * k) / (sigma * sigma)); ksum += ker[k + rad_b]; }
                    for (int k = 0; k <= 2 * rad_b; k++) ker[k] /= ksum;
                    #pragma omp parallel for schedule(static)
                    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                        float acc = 0.0f;
                        for (int k = -rad_b; k <= rad_b; k++) acc += bmap[(size_t)y * w + clampi(x + k, 0, w - 1)] * ker[k + rad_b];
                        tmp_b[(size_t)y * w + x] = acc;
                    }
                    #pragma omp parallel for schedule(static)
                    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                        float acc = 0.0f;
                        for (int k = -rad_b; k <= rad_b; k++) acc += tmp_b[(size_t)clampi(y + k, 0, h - 1) * w + x] * ker[k + rad_b];
                        bmap[(size_t)y * w + x] = acc;
                    }
                }
                free(tmp_b); free(ker);
            }
        }
        #pragma omp parallel for collapse(2)
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            float a = bmap[(size_t)y * w + x] * 0.60f;
            if (a > 0.01f) { uint8_t *p = bgra + ((size_t)y * w + x) * 4; p[0] = (uint8_t)(p[0]*(1.0f-a)+25.0f*a); p[1] = (uint8_t)(p[1]*(1.0f-a)+215.0f*a); p[2] = (uint8_t)(p[2]*(1.0f-a)+255.0f*a); }
        }
        free(bmap);
        return;
    }
    int sw = (src && src->rgba) ? src->width : fw, sh = (src && src->rgba) ? src->height : fh;
    float *map = pl_build_blurred_mask_roi((src && src->rgba) ? src->rgba : NULL, sw, sh, 0, 0, sw, sh, m);
    if (!map) return;
    float rad = has_geom ? (b_rot * (float)M_PI / 180.0f) : 0.0f;
    float cos_a = cosf(rad), sin_a = sinf(rad);
    float pv = has_geom ? b_pv * 0.35f : 0.0f, ph = has_geom ? b_ph * 0.35f : 0.0f;
    float auto_zoom = 1.0f;
    if (has_geom) {
        float asp = (float)sw / (float)sh;
        auto_zoom = fmaxf(1.0f, fmaxf(fabsf(cos_a) + fabsf(sin_a) / asp, fabsf(cos_a) + fabsf(sin_a) * asp) * (1.0f + (fabsf(pv) + fabsf(ph)) * 0.45f));
    }
    #pragma omp parallel for collapse(2)
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        float nx = cx0 + ((float)x + 0.5f) / (float)w * cw, ny = cy0 + ((float)y + 0.5f) / (float)h * ch;
        float dx = (nx - 0.5f) / auto_zoom, dy = (ny - 0.5f) / auto_zoom;
        float denom = fmaxf(0.25f, 1.0f + pv * dy + ph * dx);
        dx /= denom; dy /= denom;
        float rx = 0.5f + (dx * cos_a - dy * sin_a * ((float)sh / (float)sw));
        float ry = 0.5f + (dx * sin_a * ((float)sw / (float)sh) + dy * cos_a);
        if (rx < 0.0f || rx >= 1.0f || ry < 0.0f || ry >= 1.0f) continue;
        int sx = clampi((int)(rx * (sw - 1) + 0.5f), 0, sw - 1), sy = clampi((int)(ry * (sh - 1) + 0.5f), 0, sh - 1);
        float a = map[(size_t)sy * sw + sx] * 0.60f;
        if (a > 0.01f) { uint8_t *p = bgra + ((size_t)y * w + x) * 4; p[0] = (uint8_t)(p[0]*(1.0f-a)+25.0f*a); p[1] = (uint8_t)(p[1]*(1.0f-a)+215.0f*a); p[2] = (uint8_t)(p[2]*(1.0f-a)+255.0f*a); }
    }
    free(map);
}

static bool process_to_bgra_ex(const PlImageBuffer *src, const PlParams *params, uint8_t *out_bgra, int *out_w, int *out_h, bool use_cache) {
    if (!src || !params || !out_bgra) return false;
    int w = src->width, h = src->height;
    static pthread_mutex_t g_work_mtx = PTHREAD_MUTEX_INITIALIZER;
    static float *g_work_buf = NULL;
    static size_t g_work_cap = 0;
    size_t need_bytes = (size_t)w * (size_t)h * 4 * sizeof(float);
    float *work = NULL;
    bool work_is_shared = false;
    if (pthread_mutex_trylock(&g_work_mtx) == 0) {
        if (!g_work_buf || g_work_cap < need_bytes) {
            free(g_work_buf);
            g_work_buf = (float*)malloc(need_bytes);
            g_work_cap = g_work_buf ? need_bytes : 0;
        }
        if (g_work_buf) { work = g_work_buf; work_is_shared = true; }
        else pthread_mutex_unlock(&g_work_mtx);
    }
    if (!work) {
        work = (float*)malloc(need_bytes);
        if (!work) return false;
    }

    bool allow_cache = use_cache && ((size_t)w * (size_t)h <= g_pl_cache_max_pixels);
    if (!run_pixel_pipeline(src, params, work, allow_cache)) {
        if (params->ai_denoise_strength > -1.5f) run_denoise_stage(src, params, work);
        if (allow_cache) {
            PlImageBuffer *msrc = (PlImageBuffer*)src;
            size_t bytes = (size_t)w * h * 4 * sizeof(float);
            pthread_mutex_lock(&msrc->cache_mtx);
            if (msrc->cache_bytes != bytes) { free(msrc->cache_rgba); msrc->cache_rgba = (float*)malloc(bytes); msrc->cache_bytes = msrc->cache_rgba ? bytes : 0; }
            if (msrc->cache_rgba) { memcpy(msrc->cache_rgba, work, bytes); msrc->cache_params = *params; msrc->has_cache = true; }
            pthread_mutex_unlock(&msrc->cache_mtx);
        }
    }
    apply_extra_layers_filtered_roi(src, work, w, h, src->roi_x, src->roi_y, src->full_w, src->full_h, params, true);
    bool can_gpu_bgra = (!params->geom_enabled && !(params->agx_enabled && fabsf(params->agx_vignette) > 0.005f));
    bool gpu_res = pl_cl_begin_frame(work, w, h);
    run_tone_and_detail_roi(src, work, w, h, src->roi_x, src->roi_y, src->full_w, src->full_h, params);
    apply_extra_layers_filtered_roi(src, work, w, h, src->roi_x, src->roi_y, src->full_w, src->full_h, params, false);
    if (gpu_res && can_gpu_bgra) {
        float cx0 = params->crop_enabled ? clampf(params->crop_x, 0.0f, 0.95f) : 0.0f;
        float cy0 = params->crop_enabled ? clampf(params->crop_y, 0.0f, 0.95f) : 0.0f;
        float cw = params->crop_enabled ? clampf(params->crop_w, 0.05f, 1.0f - cx0) : 1.0f;
        float ch = params->crop_enabled ? clampf(params->crop_h, 0.05f, 1.0f - cy0) : 1.0f;
        int dw = (int)roundf(w * cw), dh = (int)roundf(h * ch);
        if (dw < 1) dw = 1; if (dh < 1) dh = 1;
        if (out_w) *out_w = dw; if (out_h) *out_h = dh;
        if (pl_cl_render_to_bgra(w, h, cx0, cy0, cw, ch, out_bgra, dw, dh)) {
            if (work_is_shared) pthread_mutex_unlock(&g_work_mtx); else free(work);
            return true;
        }
    }
    pl_cl_end_frame(work, w, h);

    if (params->agx_enabled && fabsf(params->agx_vignette) > 0.005f) {
        float vig = clampf(params->agx_vignette, -1.0f, 0.6f);
        float cx_v = (float)w * 0.5f, cy_v = (float)h * 0.5f;
        float inv_rx = 1.0f / fmaxf(cx_v, 1.0f), inv_ry = 1.0f / fmaxf(cy_v, 1.0f);
        #pragma omp parallel for collapse(2)
        for (int y = 0; y < h; y++) {
            for (int x = 0; x < w; x++) {
                float dx = ((float)x - cx_v) * inv_rx, dy = ((float)y - cy_v) * inv_ry;
                float t = clampf((dx * dx + dy * dy - 0.18f) / 1.45f, 0.0f, 1.0f);
                float gain = powf(2.0f, vig * (t * t * (3.0f - 2.0f * t)) * 1.65f);
                float *px = work + ((size_t)y * (size_t)w + (size_t)x) * 4;
                px[0] *= gain; px[1] *= gain; px[2] *= gain;
            }
        }
    }

    float cx0 = params->crop_enabled ? clampf(params->crop_x, 0.0f, 0.95f) : 0.0f;
    float cy0 = params->crop_enabled ? clampf(params->crop_y, 0.0f, 0.95f) : 0.0f;
    float cw = params->crop_enabled ? clampf(params->crop_w, 0.05f, 1.0f - cx0) : 1.0f;
    float ch = params->crop_enabled ? clampf(params->crop_h, 0.05f, 1.0f - cy0) : 1.0f;

    int dw = (int)roundf(w * cw);
    int dh = (int)roundf(h * ch);
    if (dw < 1) dw = 1;
    if (dh < 1) dh = 1;
    if (out_w) *out_w = dw;
    if (out_h) *out_h = dh;

    float rad = params->geom_enabled ? (params->rotate_deg * (float)M_PI / 180.0f) : 0.0f;
    float cos_a = cosf(rad), sin_a = sinf(rad);
    float pv = params->geom_enabled ? params->persp_v * 0.35f : 0.0f;
    float ph = params->geom_enabled ? params->persp_h * 0.35f : 0.0f;

    bool active_geom = (params->geom_enabled && (fabsf(params->rotate_deg) > 0.01f || fabsf(params->persp_v) > 0.001f || fabsf(params->persp_h) > 0.001f));
    /* Automaticky zoom pri natoceni/perspektive, aby v rozich nevznikaly cerne trojuhelniky */
    float auto_zoom = 1.0f;
    if (active_geom) {
        float abs_s = fabsf(sin_a), abs_c = fabsf(cos_a);
        float asp = (float)w / (float)h;
        float rot_zoom = fmaxf(abs_c + abs_s / asp, abs_c + abs_s * asp);
        float persp_zoom = 1.0f + (fabsf(pv) + fabsf(ph)) * 0.45f;
        auto_zoom = fmaxf(1.0f, rot_zoom * persp_zoom);
    }

    if (!active_geom) {
        #pragma omp parallel for collapse(2)
        for (int y = 0; y < dh; y++) {
            for (int x = 0; x < dw; x++) {
                int sx = clampi((int)(((float)(cx0 * w) + ((float)x + 0.5f) / (float)dw * (cw * w))), 0, w - 1);
                int sy = clampi((int)(((float)(cy0 * h) + ((float)y + 0.5f) / (float)dh * (ch * h))), 0, h - 1);
                const float *p00 = work + ((size_t)sy * (size_t)w + (size_t)sx) * 4;
                uint8_t *dst = out_bgra + ((size_t)y * (size_t)dw + (size_t)x) * 4;
                *(dst + 0) = (uint8_t)clampf(linear_to_srgb(p00[2]) * 255.0f + 0.5f, 0.0f, 255.0f);
                *(dst + 1) = (uint8_t)clampf(linear_to_srgb(p00[1]) * 255.0f + 0.5f, 0.0f, 255.0f);
                *(dst + 2) = (uint8_t)clampf(linear_to_srgb(p00[0]) * 255.0f + 0.5f, 0.0f, 255.0f);
                *(dst + 3) = 255;
            }
        }
        if (work_is_shared) pthread_mutex_unlock(&g_work_mtx); else free(work);
        return true;
    }

    #pragma omp parallel for collapse(2)
    for (int y = 0; y < dh; y++) {
        for (int x = 0; x < dw; x++) {
            float nx = cx0 + ((float)x + 0.5f) / (float)dw * cw;
            float ny = cy0 + ((float)y + 0.5f) / (float)dh * ch;

            float dx = (nx - 0.5f) / auto_zoom;
            float dy = (ny - 0.5f) / auto_zoom;
            float denom = fmaxf(0.25f, 1.0f + pv * dy + ph * dx);
            dx /= denom;
            dy /= denom;

            float rx = 0.5f + (dx * cos_a - dy * sin_a * ((float)h / (float)w));
            float ry = 0.5f + (dx * sin_a * ((float)w / (float)h) + dy * cos_a);

            uint8_t *dst = out_bgra + ((size_t)y * dw + x) * 4;
            if (rx < 0.0f || rx >= 1.0f || ry < 0.0f || ry >= 1.0f) {
                *(dst + 0) = 18; *(dst + 1) = 18; *(dst + 2) = 18; *(dst + 3) = 255;
            } else {
                /* Subpixelova bilinearni interpolace bez zubatych hran */
                float fx = rx * (w - 1);
                float fy = ry * (h - 1);
                int x0 = (int)fx, y0 = (int)fy;
                int x1 = (x0 + 1 < w) ? x0 + 1 : x0;
                int y1 = (y0 + 1 < h) ? y0 + 1 : y0;
                float tx = fx - x0, ty = fy - y0;
                float w00 = (1.0f - tx) * (1.0f - ty);
                float w10 = tx * (1.0f - ty);
                float w01 = (1.0f - tx) * ty;
                float w11 = tx * ty;

                const float *p00 = work + ((size_t)y0 * w + x0) * 4;
                const float *p10 = work + ((size_t)y0 * w + x1) * 4;
                const float *p01 = work + ((size_t)y1 * w + x0) * 4;
                const float *p11 = work + ((size_t)y1 * w + x1) * 4;

                float r = *(p00 + 0) * w00 + *(p10 + 0) * w10 + *(p01 + 0) * w01 + *(p11 + 0) * w11;
                float g = *(p00 + 1) * w00 + *(p10 + 1) * w10 + *(p01 + 1) * w01 + *(p11 + 1) * w11;
                float b = *(p00 + 2) * w00 + *(p10 + 2) * w10 + *(p01 + 2) * w01 + *(p11 + 2) * w11;

                uint32_t h1 = (uint32_t)(((size_t)y * (size_t)dw + (size_t)x) * 1973u + 26699u); h1 = (h1 << 13) ^ h1;
                float d1 = (float)((h1 * (h1 * h1 * 15731u + 789221u) + 1376312589u) & 0x7fffffffu) / 2147483648.0f;
                uint32_t h2 = (uint32_t)(((size_t)y * (size_t)dw + (size_t)x) * 9277u + 13337u); h2 = (h2 << 13) ^ h2;
                float d2 = (float)((h2 * (h2 * h2 * 15731u + 789221u) + 1376312589u) & 0x7fffffffu) / 2147483648.0f;
                float dth = (d1 + d2 - 1.0f) * 0.55f;
                *(dst + 0) = (uint8_t)clampf(linear_to_srgb(b) * 255.0f + 0.5f + dth, 0.0f, 255.0f);
                *(dst + 1) = (uint8_t)clampf(linear_to_srgb(g) * 255.0f + 0.5f + dth, 0.0f, 255.0f);
                *(dst + 2) = (uint8_t)clampf(linear_to_srgb(r) * 255.0f + 0.5f + dth, 0.0f, 255.0f);
                *(dst + 3) = 255;
            }
        }
    }
    if (work_is_shared) pthread_mutex_unlock(&g_work_mtx); else free(work);
    return true;
}

bool pl_process_to_bgra(const PlImageBuffer *src, const PlParams *params, uint8_t *out_bgra, int *out_w, int *out_h) {
    return process_to_bgra_ex(src, params, out_bgra, out_w, out_h, true);
}

bool pl_process_roi_to_bgra(const PlImageBuffer *src, const PlParams *params, int rx, int ry, int rw, int rh, uint8_t *out_bgra, int *out_w, int *out_h) {
    if (!src || !src->rgba || !params || !out_bgra || rw <= 0 || rh <= 0) return false;
    bool has_g = (params->geom_enabled && (fabsf(params->rotate_deg) > 0.01f || fabsf(params->persp_v) > 0.001f || fabsf(params->persp_h) > 0.001f));
    if (params->crop_enabled || has_g) {
        PlImageBuffer *tmp_bk = pl_bake_geometry(src, params);
        if (!tmp_bk) return false;
        PlParams p_nb = *params;
        p_nb.crop_enabled = false;
        p_nb.geom_enabled = false;
        bool ok_b = pl_process_roi_to_bgra(tmp_bk, &p_nb, rx, ry, rw, rh, out_bgra, out_w, out_h);
        pl_free_image(tmp_bk);
        free(tmp_bk);
        return ok_b;
    }
    int x0 = rx < 0 ? 0 : rx;
    int y0 = ry < 0 ? 0 : ry;
    int x1 = (rx + rw > src->width) ? src->width : (rx + rw);
    int y1 = (ry + rh > src->height) ? src->height : (ry + rh);
    int cw = x1 - x0, ch = y1 - y0;
    if (cw <= 0 || ch <= 0) return false;

    PlImageBuffer sub;
    memset(&sub, 0, sizeof(PlImageBuffer));
    memcpy(sub.camera_make, src->camera_make, sizeof(src->camera_make));
    memcpy(sub.camera_model, src->camera_model, sizeof(src->camera_model));
    memcpy(sub.lens_model, src->lens_model, sizeof(src->lens_model));
    sub.focal_len = src->focal_len; sub.aperture = src->aperture; sub.distance = src->distance;
    sub.width = cw;
    sub.height = ch;
    sub.roi_x = x0; sub.roi_y = y0; sub.full_w = src->width; sub.full_h = src->height;
    sub.has_baked_geom = src->has_baked_geom;
    sub.lens_baked = src->lens_baked;
    sub.bake_cx0 = src->bake_cx0; sub.bake_cy0 = src->bake_cy0;
    sub.bake_cw = src->bake_cw; sub.bake_ch = src->bake_ch;
    sub.bake_rot = src->bake_rot; sub.bake_pv = src->bake_pv; sub.bake_ph = src->bake_ph;
    sub.bake_orig_w = src->bake_orig_w; sub.bake_orig_h = src->bake_orig_h;
    sub.rgba = (float*)malloc((size_t)cw * (size_t)ch * 4 * sizeof(float));
    if (!sub.rgba) return false;
    if (src->rgba_orig) { sub.rgba_orig = (float*)malloc((size_t)cw * (size_t)ch * 4 * sizeof(float)); if (!sub.rgba_orig) { free(sub.rgba); return false; } }
    for (int y = 0; y < ch; y++) {
        if (sub.rgba_orig) memcpy(sub.rgba_orig + (size_t)y * (size_t)cw * 4, src->rgba_orig + ((size_t)(y0 + y) * (size_t)src->width + (size_t)x0) * 4, (size_t)cw * 4 * sizeof(float));
        memcpy(sub.rgba + (size_t)y * cw * 4, src->rgba + ((size_t)(y0 + y) * src->width + x0) * 4, (size_t)cw * 4 * sizeof(float));
    }
    size_t rbytes = (size_t)cw * (size_t)ch * 4 * sizeof(float);
    bool full_cache_hit = false;
    pthread_mutex_lock(&((PlImageBuffer *)src)->cache_mtx);
    if (src->has_cache && src->cache_rgba && src->cache_bytes == (size_t)src->width * (size_t)src->height * 4 * sizeof(float) &&
        src->cache_params.wb_enabled == params->wb_enabled &&
        fabsf(src->cache_params.wb_temp - params->wb_temp) < 0.01f && fabsf(src->cache_params.wb_tint - params->wb_tint) < 0.0001f &&
        src->cache_params.lens_enabled == params->lens_enabled && src->cache_params.lens_distortion == params->lens_distortion &&
        src->cache_params.lens_vignetting == params->lens_vignetting && src->cache_params.lens_tca == params->lens_tca &&
        src->cache_params.ai_denoise_mode == params->ai_denoise_mode &&
        (params->ai_denoise_strength <= -1.5f || fabsf(src->cache_params.ai_denoise_strength - params->ai_denoise_strength) < 0.001f) &&
        src->cache_params.denoise_enabled == params->denoise_enabled &&
        (!params->denoise_enabled || (fabsf(src->cache_params.denoise_luma - params->denoise_luma) < 0.001f &&
         fabsf(src->cache_params.denoise_chroma - params->denoise_chroma) < 0.001f &&
         fabsf(src->cache_params.denoise_blotches - params->denoise_blotches) < 0.001f &&
         fabsf(src->cache_params.denoise_diffuse - params->denoise_diffuse) < 0.001f &&
         params->denoise_mask.brush_count == 0 && memcmp(&src->cache_params.denoise_mask, &params->denoise_mask, sizeof(PlModuleMask)) == 0))) {
        for (int y = 0; y < ch; y++) {
            memcpy(sub.rgba + (size_t)y * (size_t)cw * 4,
                   src->cache_rgba + ((size_t)(y0 + y) * (size_t)src->width + (size_t)x0) * 4,
                   (size_t)cw * 4 * sizeof(float));
        }
        full_cache_hit = true;
    }
    pthread_mutex_unlock(&((PlImageBuffer *)src)->cache_mtx);

    if (full_cache_hit) {
        sub.cache_rgba = (float*)malloc(rbytes);
        if (sub.cache_rgba) { memcpy(sub.cache_rgba, sub.rgba, rbytes); sub.cache_bytes = rbytes; sub.cache_params = *params; sub.has_cache = true; }
    } else {
    pthread_mutex_lock(&g_roi_mtx);
    bool roi_hit = (g_roi_rgba && g_roi_bytes == rbytes && g_roi_src == src &&
        g_roi_x == x0 && g_roi_y == y0 && g_roi_w == cw && g_roi_h == ch &&
        g_roi_params.wb_enabled == params->wb_enabled &&
        fabsf(g_roi_params.wb_temp - params->wb_temp) < 0.01f && fabsf(g_roi_params.wb_tint - params->wb_tint) < 0.0001f &&
        g_roi_params.lens_enabled == params->lens_enabled && g_roi_params.lens_distortion == params->lens_distortion &&
        g_roi_params.lens_vignetting == params->lens_vignetting && g_roi_params.lens_tca == params->lens_tca &&
        g_roi_params.ai_denoise_mode == params->ai_denoise_mode &&
        (params->ai_denoise_strength <= -1.5f || fabsf(g_roi_params.ai_denoise_strength - params->ai_denoise_strength) < 0.001f) &&
        g_roi_params.denoise_enabled == params->denoise_enabled &&
        (!params->denoise_enabled || (fabsf(g_roi_params.denoise_luma - params->denoise_luma) < 0.001f &&
         fabsf(g_roi_params.denoise_chroma - params->denoise_chroma) < 0.001f &&
         fabsf(g_roi_params.denoise_blotches - params->denoise_blotches) < 0.001f &&
         fabsf(g_roi_params.denoise_diffuse - params->denoise_diffuse) < 0.001f &&
         params->denoise_mask.brush_count == 0 && memcmp(&g_roi_params.denoise_mask, &params->denoise_mask, sizeof(PlModuleMask)) == 0)));
    if (roi_hit) {
        memcpy(sub.rgba, g_roi_rgba, rbytes);
        pthread_mutex_unlock(&g_roi_mtx);
        sub.cache_rgba = (float*)malloc(rbytes);
        if (sub.cache_rgba) { memcpy(sub.cache_rgba, sub.rgba, rbytes); sub.cache_bytes = rbytes; sub.cache_params = *params; sub.has_cache = true; }
    } else {
        pthread_mutex_unlock(&g_roi_mtx);
        if (!run_pixel_pipeline(&sub, params, sub.rgba, false)) {
            if (params->ai_denoise_strength > -1.5f) run_denoise_stage(&sub, params, sub.rgba);
        }
        pthread_mutex_lock(&g_roi_mtx);
        if (g_roi_bytes != rbytes) { free(g_roi_rgba); g_roi_rgba = (float*)malloc(rbytes); g_roi_bytes = g_roi_rgba ? rbytes : 0; }
        if (g_roi_rgba) {
            memcpy(g_roi_rgba, sub.rgba, rbytes);
            g_roi_src = src; g_roi_x = x0; g_roi_y = y0; g_roi_w = cw; g_roi_h = ch; g_roi_params = *params;
        }
        pthread_mutex_unlock(&g_roi_mtx);
        sub.cache_rgba = (float*)malloc(rbytes);
        if (sub.cache_rgba) { memcpy(sub.cache_rgba, sub.rgba, rbytes); sub.cache_bytes = rbytes; sub.cache_params = *params; sub.has_cache = true; }
    }
    }
    bool ok = process_to_bgra_ex(&sub, params, out_bgra, out_w, out_h, true);
    free(sub.cache_rgba);
    free(sub.rgba_orig);
    free(sub.rgba);
    return ok;
}

static inline float lanczos3_weight(float x) {
    x = fabsf(x);
    if (x < 1e-6f) return 1.0f;
    if (x >= 3.0f) return 0.0f;
    float pix = (float)M_PI * x;
    return (sinf(pix) / pix) * (sinf(pix / 3.0f) / (pix / 3.0f));
}

static uint8_t* resample_bgra_hq(const uint8_t *src, int sw, int sh, int dw, int dh, bool use_lanczos) {
    uint8_t *dst = (uint8_t*)malloc((size_t)dw * (size_t)dh * 4);
    if (!dst) return NULL;
    if (sw == dw && sh == dh) {
        memcpy(dst, src, (size_t)dw * (size_t)dh * 4);
        return dst;
    }
    float sx_ratio = (float)sw / (float)dw;
    float sy_ratio = (float)sh / (float)dh;

    if (!use_lanczos) {
        #pragma omp parallel for collapse(2)
        for (int y = 0; y < dh; y++) {
            for (int x = 0; x < dw; x++) {
                float fx = ((float)x + 0.5f) * sx_ratio - 0.5f;
                float fy = ((float)y + 0.5f) * sy_ratio - 0.5f;
                int x0 = (int)floorf(fx), y0 = (int)floorf(fy);
                float tx = fx - x0, ty = fy - y0;
                int ix0 = (x0 < 0) ? 0 : (x0 >= sw ? sw - 1 : x0);
                int iy0 = (y0 < 0) ? 0 : (y0 >= sh ? sh - 1 : y0);
                int ix1 = (ix0 + 1 < sw) ? ix0 + 1 : ix0;
                int iy1 = (iy0 + 1 < sh) ? iy0 + 1 : iy0;
                const uint8_t *p00 = src + ((size_t)iy0 * sw + ix0) * 4;
                const uint8_t *p10 = src + ((size_t)iy0 * sw + ix1) * 4;
                const uint8_t *p01 = src + ((size_t)iy1 * sw + ix0) * 4;
                const uint8_t *p11 = src + ((size_t)iy1 * sw + ix1) * 4;
                uint8_t *d = dst + ((size_t)y * dw + x) * 4;
                for (int c = 0; c < 4; c++) {
                    float v = p00[c] * (1.0f - tx) * (1.0f - ty) +
                              p10[c] * tx * (1.0f - ty) +
                              p01[c] * (1.0f - tx) * ty +
                              p11[c] * tx * ty;
                    d[c] = (uint8_t)clampf(v + 0.5f, 0.0f, 255.0f);
                }
            }
        }
        return dst;
    }

    float scale_x = sx_ratio > 1.0f ? sx_ratio : 1.0f;
    float scale_y = sy_ratio > 1.0f ? sy_ratio : 1.0f;
    int rad_x = (int)ceilf(3.0f * scale_x);
    int rad_y = (int)ceilf(3.0f * scale_y);

    float *tmp = (float*)malloc((size_t)sh * (size_t)dw * 3 * sizeof(float));
    if (!tmp) { free(dst); return NULL; }

    #pragma omp parallel for collapse(2)
    for (int y = 0; y < sh; y++) {
        for (int x = 0; x < dw; x++) {
            float center = ((float)x + 0.5f) * sx_ratio - 0.5f;
            int start = (int)floorf(center) - rad_x;
            int end = (int)ceilf(center) + rad_x;
            float sum_b = 0.0f, sum_g = 0.0f, sum_r = 0.0f, wsum = 0.0f;
            const uint8_t *row = src + (size_t)y * sw * 4;
            for (int ix = start; ix <= end; ix++) {
                int cx = (ix < 0) ? 0 : (ix >= sw ? sw - 1 : ix);
                float w = lanczos3_weight((ix - center) / scale_x);
                const uint8_t *p = row + (size_t)cx * 4;
                sum_b += p[0] * w;
                sum_g += p[1] * w;
                sum_r += p[2] * w;
                wsum += w;
            }
            float inv = (wsum > 1e-6f) ? (1.0f / wsum) : 1.0f;
            float *tp = tmp + ((size_t)y * dw + x) * 3;
            tp[0] = sum_b * inv;
            tp[1] = sum_g * inv;
            tp[2] = sum_r * inv;
        }
    }

    #pragma omp parallel for collapse(2)
    for (int y = 0; y < dh; y++) {
        for (int x = 0; x < dw; x++) {
            float center = ((float)y + 0.5f) * sy_ratio - 0.5f;
            int start = (int)floorf(center) - rad_y;
            int end = (int)ceilf(center) + rad_y;
            float sum_b = 0.0f, sum_g = 0.0f, sum_r = 0.0f, wsum = 0.0f;
            for (int iy = start; iy <= end; iy++) {
                int cy = (iy < 0) ? 0 : (iy >= sh ? sh - 1 : iy);
                float w = lanczos3_weight((iy - center) / scale_y);
                const float *tp = tmp + ((size_t)cy * dw + x) * 3;
                sum_b += tp[0] * w;
                sum_g += tp[1] * w;
                sum_r += tp[2] * w;
                wsum += w;
            }
            float inv = (wsum > 1e-6f) ? (1.0f / wsum) : 1.0f;
            uint8_t *d = dst + ((size_t)y * dw + x) * 4;
            d[0] = (uint8_t)clampf(sum_b * inv + 0.5f, 0.0f, 255.0f);
            d[1] = (uint8_t)clampf(sum_g * inv + 0.5f, 0.0f, 255.0f);
            d[2] = (uint8_t)clampf(sum_r * inv + 0.5f, 0.0f, 255.0f);
            d[3] = 255;
        }
    }
    free(tmp);
    return dst;
}

bool pl_export_image_ex(const char *src_path, const char *dst_path, const PlParams *params, int format, int quality, int max_w, int max_h, bool allow_upscale, bool lanczos, int exif_orientation) {
    PlImageBuffer *full = pl_load_image_with_params(src_path, 0, exif_orientation, params, true);
    if (!full) return false;
    int w = full->width, h = full->height;
    uint8_t *bgra = (uint8_t*)malloc((size_t)w * (size_t)h * 4);
    if (!bgra) { pl_free_image(full); free(full); return false; }

    int ow = 0, oh = 0;
    if (!pl_process_to_bgra(full, params, bgra, &ow, &oh)) {
        free(bgra); pl_free_image(full); free(full); return false;
    }
    pl_free_image(full);

    int tw = ow, th = oh;
    if (max_w > 0 || max_h > 0) {
        double sx = (max_w > 0) ? ((double)max_w / (double)ow) : 1e9;
        double sy = (max_h > 0) ? ((double)max_h / (double)oh) : 1e9;
        double sc = fmin(sx, sy);
        if (!allow_upscale && sc > 1.0) sc = 1.0;
        if (fabs(sc - 1.0) > 1e-4) {
            double ar = (double)ow / (double)oh;
            static const double std_num[] = { 3.0, 2.0, 4.0, 3.0, 16.0, 9.0, 1.0, 5.0, 4.0, 7.0, 5.0, 1.41421356237, 1.0 };
            static const double std_den[] = { 2.0, 3.0, 3.0, 4.0,  9.0, 16.0, 1.0, 4.0, 5.0, 5.0, 7.0, 1.0, 1.41421356237 };
            bool snapped = false;
            for (int k = 0; k < 13; k++) {
                double sar = std_num[k] / std_den[k];
                if (fabs(ar - sar) / sar < 0.004) {
                    if (ow >= oh) {
                        tw = (int)fmax(1.0, round((double)ow * sc));
                        th = (int)fmax(1.0, round((double)tw * std_den[k] / std_num[k]));
                    } else {
                        th = (int)fmax(1.0, round((double)oh * sc));
                        tw = (int)fmax(1.0, round((double)th * std_num[k] / std_den[k]));
                    }
                    snapped = true;
                    break;
                }
            }
            if (!snapped) {
                tw = (int)fmax(1.0, round((double)ow * sc));
                th = (int)fmax(1.0, round((double)oh * sc));
            }
        }
    }

    uint8_t *final_bgra = bgra;
    if (tw != ow || th != oh) {
        uint8_t *resized = resample_bgra_hq(bgra, ow, oh, tw, th, lanczos);
        free(bgra);
        if (!resized) return false;
        final_bgra = resized;
    }

    GdkPixbuf *pb = gdk_pixbuf_new(GDK_COLORSPACE_RGB, FALSE, 8, tw, th);
    if (!pb) { free(final_bgra); return false; }
    int rs = gdk_pixbuf_get_rowstride(pb);
    uint8_t *px = gdk_pixbuf_get_pixels(pb);

    #pragma omp parallel for collapse(2)
    for (int y = 0; y < th; y++) {
        for (int x = 0; x < tw; x++) {
            const uint8_t *s = final_bgra + ((size_t)y * tw + x) * 4;
            uint8_t *d = px + (size_t)y * rs + (size_t)x * 3;
            d[0] = s[2];
            d[1] = s[1];
            d[2] = s[0];
        }
    }

    GError *err = NULL;
    bool ok = false;
    if (format == 1) {
        char cstr[16];
        int comp = (int)clampf((float)quality, 1.0f, 9.0f);
        snprintf(cstr, sizeof(cstr), "%d", comp);
        ok = gdk_pixbuf_save(pb, dst_path, "png", &err, "compression", cstr, NULL);
    } else {
        char qstr[16];
        int q = (int)clampf((float)quality, 50.0f, 100.0f);
        snprintf(qstr, sizeof(qstr), "%d", q);
        ok = gdk_pixbuf_save(pb, dst_path, "jpeg", &err, "quality", qstr, NULL);
    }
    if (err) g_error_free(err);

    g_object_unref(pb);
    free(final_bgra);
    return ok;
}

bool pl_export_jpeg(const char *src_path, const char *dst_jpeg_path, const PlParams *params, int jpeg_quality) {
    PlImageBuffer *full = pl_load_image(src_path, 0);
    if (!full) return false;
    int w = full->width, h = full->height;
    uint8_t *bgra = (uint8_t*)malloc((size_t)w * h * 4);
    if (!bgra) { pl_free_image(full); free(full); return false; }

    int ow = 0, oh = 0;
    if (!pl_process_to_bgra(full, params, bgra, &ow, &oh)) {
        free(bgra); pl_free_image(full); free(full); return false;
    }

    GdkPixbuf *pb = gdk_pixbuf_new(GDK_COLORSPACE_RGB, FALSE, 8, ow, oh);
    if (!pb) { free(bgra); pl_free_image(full); free(full); return false; }
    int rs = gdk_pixbuf_get_rowstride(pb);
    uint8_t *px = gdk_pixbuf_get_pixels(pb);

    #pragma omp parallel for collapse(2)
    for (int y = 0; y < oh; y++) {
        for (int x = 0; x < ow; x++) {
            const uint8_t *s = bgra + ((size_t)y * ow + x) * 4;
            uint8_t *d = px + y * rs + x * 3;
            *(d + 0) = *(s + 2);
            *(d + 1) = *(s + 1);
            *(d + 2) = *(s + 0);
        }
    }

    char qstr[16];
    snprintf(qstr, sizeof(qstr), "%d", (int)clampf((float)jpeg_quality, 50.0f, 100.0f));
    GError *err = NULL;
    bool ok = gdk_pixbuf_save(pb, dst_jpeg_path, "jpeg", &err, "quality", qstr, NULL);
    if (err) g_error_free(err);

    g_object_unref(pb);
    free(bgra);
    pl_free_image(full);
    free(full);
    return ok;
}
