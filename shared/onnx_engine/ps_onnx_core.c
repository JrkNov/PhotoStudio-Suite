#define _GNU_SOURCE
#include "ps_onnx_core.h"
#include <onnxruntime_c_api.h>
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <poll.h>
#include <glob.h>
#include <pthread.h>

static int g_gpu_checked = 0;
static volatile float g_ai_prog = 0.0f;
float ps_onnx_get_progress(void) { return g_ai_prog; }
void ps_onnx_set_progress(float p) { g_ai_prog = p; }
static int g_gpu_avail = 0;
static int g_w_in = -1;
static int g_w_out = -1;
static pid_t g_w_pid = -1;
static pthread_mutex_t g_worker_mtx = PTHREAD_MUTEX_INITIALIZER;

static int read_all(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    size_t got = 0;
    while (got < len) {
        struct pollfd pfd = { fd, POLLIN, 0 };
        int pr = poll(&pfd, 1, 25000);
        if (pr <= 0) return 0;
        ssize_t r = read(fd, p + got, len - got);
        if (r <= 0) return 0;
        got += (size_t)r;
    }
    return 1;
}

static int write_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t sent = 0;
    while (sent < len) {
        ssize_t w = write(fd, p + sent, len - sent);
        if (w <= 0) return 0;
        sent += (size_t)w;
    }
    return 1;
}

static int find_worker_paths(char *py_out, size_t py_sz, char *wk_out, size_t wk_sz) {
    const char *home = getenv("HOME");
    if (!home) return 0;
    snprintf(py_out, py_sz, "%s/.local/share/photodenoise/venv/bin/python3", home);
    if (access(py_out, X_OK) != 0) return 0;

    snprintf(wk_out, wk_sz, "%s/Dokumenty/Debian/PhotoStudio-Suite/PhotoDenoise/tools/onnx_gpu_worker.py", home);
    if (access(wk_out, R_OK) == 0) return 1;
    snprintf(wk_out, wk_sz, "/usr/share/photodenoise/onnx_gpu_worker.py");
    return access(wk_out, R_OK) == 0;
}

int ps_onnx_has_cuda_support(void) {
    if (!g_gpu_checked) {
        g_gpu_checked = 1;
        char py[512], wk[512];
        g_gpu_avail = find_worker_paths(py, sizeof(py), wk, sizeof(wk)) ? 1 : 0;
    }
    return g_gpu_avail;
}

static int ensure_gpu_worker(const char *onnx_path) {
    char py[512], wk[512];
    if (!find_worker_paths(py, sizeof(py), wk, sizeof(wk))) return 0;

    if (g_w_pid <= 0 || g_w_in < 0 || g_w_out < 0) {
        signal(SIGPIPE, SIG_IGN);
        int p_in[2], p_out[2];
        if (pipe(p_in) != 0 || pipe(p_out) != 0) return 0;
        pid_t pid = fork();
        if (pid < 0) return 0;
        if (pid == 0) {
            glob_t gl; char gp[4096]; const char *hm = getenv("HOME");
            snprintf(gp, sizeof(gp), "%s/.local/share/photodenoise/venv/lib/python*/site-packages/nvidia/*/lib", hm ? hm : "");
            if (glob(gp, 0, NULL, &gl) == 0 && gl.gl_pathc > 0) {
                char ld[8192] = {0};
                for (size_t i = 0; i < gl.gl_pathc; i++) { if (i > 0) strncat(ld, ":", sizeof(ld)-strlen(ld)-1); strncat(ld, gl.gl_pathv[i], sizeof(ld)-strlen(ld)-1); }
                setenv("LD_LIBRARY_PATH", ld, 1); globfree(&gl);
            }
            dup2(p_in[0], STDIN_FILENO);
            dup2(p_out[1], STDOUT_FILENO);
            close(p_in[0]); close(p_in[1]);
            close(p_out[0]); close(p_out[1]);
            execl(py, py, wk, (char *)NULL);
            _exit(127);
        }
        close(p_in[0]); close(p_out[1]);
        g_w_pid = pid; g_w_in = p_in[1]; g_w_out = p_out[0];
    }

    uint32_t cmd = 1, plen = (uint32_t)strlen(onnx_path), ok = 0;
    if (!write_all(g_w_in, &cmd, 4) || !write_all(g_w_in, &plen, 4) || !write_all(g_w_in, onnx_path, plen) || !read_all(g_w_out, &ok, 4)) {
        if (g_w_in >= 0) close(g_w_in);
        if (g_w_out >= 0) close(g_w_out);
        if (g_w_pid > 0) { waitpid(g_w_pid, NULL, WNOHANG); g_w_pid = -1; } g_w_in = -1; g_w_out = -1;
        return 0;
    }
    return ok == 1;
}

typedef struct {
    char onnx_path[512];
    int width;
    int height;
    unsigned int filters;
    float black_level;
    float white_level;
    float iso;
    uint64_t raw_hash;
    float wb[3];
    float *norm;
    float *acc;
    float *wsum;
} OnnxRawCache;

static OnnxRawCache g_raw_cache = {0};
static pthread_mutex_t g_cache_mtx = PTHREAD_MUTEX_INITIALIZER;

static uint64_t compute_bayer_hash(const uint16_t *data, size_t npix) {
    uint64_t h = 14695981039346656037ULL;
    size_t step = (npix > 8192) ? (npix / 8192) : 1;
    for (size_t i = 0; i < npix; i += step) {
        h ^= (uint64_t)data[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static void free_raw_cache_locked(void) {
    free(g_raw_cache.norm);
    free(g_raw_cache.acc);
    free(g_raw_cache.wsum);
    memset(&g_raw_cache, 0, sizeof(g_raw_cache));
}

__attribute__((destructor))
static void cleanup_gpu_worker(void) {
    pthread_mutex_lock(&g_worker_mtx);
    if (g_w_in >= 0) {
        uint32_t cmd = 0;
        ssize_t r = write(g_w_in, &cmd, 4);
        (void)r;
        close(g_w_in);
        g_w_in = -1;
    }
    if (g_w_out >= 0) {
        close(g_w_out);
        g_w_out = -1;
    }
    if (g_w_pid > 0) { waitpid(g_w_pid, NULL, WNOHANG); g_w_pid = -1; }
    pthread_mutex_unlock(&g_worker_mtx);
    pthread_mutex_lock(&g_cache_mtx);
    free_raw_cache_locked();
    pthread_mutex_unlock(&g_cache_mtx);
}

static void load_pdcal_json(const char *path, float *rn_base, float *rn_slope, float shot_slope[3]) {
    *rn_base = 0.0004f; *rn_slope = 0.00008f;
    shot_slope[0] = 0.00012f; shot_slope[1] = 0.00008f; shot_slope[2] = 0.00012f;
    if (!path || !path[0]) return;
    FILE *f = fopen(path, "r");
    if (!f) return;
    char buf[4096];
    size_t n = fread(buf, 1, sizeof(buf) - 1, f);
    fclose(f);
    buf[n] = '\0';
    const char *p = strstr(buf, "\"read_noise_base\"");
    if (p && (p = strchr(p, ':'))) *rn_base = strtof(p + 1, NULL);
    p = strstr(buf, "\"read_noise_iso_slope\"");
    if (p && (p = strchr(p, ':'))) *rn_slope = strtof(p + 1, NULL);
    p = strstr(buf, "\"shot_noise_slope\"");
    if (p && (p = strchr(p, '['))) sscanf(p + 1, " %f , %f , %f", &shot_slope[0], &shot_slope[1], &shot_slope[2]);
}

static inline float sample_mirror(const float *buf, int w, int h, int y, int x) {
    if (y < 0) y = -y;
    if (x < 0) x = -x;
    if (y >= h) y = 2 * h - 2 - y;
    if (x >= w) x = 2 * w - 2 - x;
    if (y < 0) y = 0;
    if (x < 0) x = 0;
    if (y >= h) y = h - 1;
    if (x >= w) x = w - 1;
    return buf[(size_t)y * w + x];
}

static void fill_6ch_1x1_tile(
    const float *norm_wb, int img_w, int img_h, int y0, int x0, int tile_sz,
    int r_dy, int r_dx, int g1_dy, int g1_dx, int g2_dy, int g2_dx,
    float rn, const float shot_slope[3], float iso_ratio, float *out_tensor
) {
    size_t plane = (size_t)tile_sz * tile_sz;
    float *p_gint = out_tensor + 0 * plane, *p_mr = out_tensor + 1 * plane;
    float *p_mg1 = out_tensor + 2 * plane, *p_mg2 = out_tensor + 3 * plane;
    float *p_mb = out_tensor + 4 * plane, *p_sig = out_tensor + 5 * plane;
    memset(p_mr, 0, plane * sizeof(float)); memset(p_mg1, 0, plane * sizeof(float));
    memset(p_mg2, 0, plane * sizeof(float)); memset(p_mb, 0, plane * sizeof(float));

    for (int ty = 0; ty < tile_sz; ty++) {
        int y = y0 + ty, py = ty & 1;
        for (int tx = 0; tx < tile_sz; tx++) {
            int x = x0 + tx, px = tx & 1;
            size_t idx = (size_t)ty * tile_sz + tx;
            float val = sample_mirror(norm_wb, img_w, img_h, y, x);
            float vpos = val > 0.0f ? val : 0.0f;
            int c_idx = 1;
            if (py == r_dy && px == r_dx) { p_mr[idx] = val; c_idx = 0; }
            else if (py == g1_dy && px == g1_dx) { p_mg1[idx] = val; c_idx = 1; }
            else if (py == g2_dy && px == g2_dx) { p_mg2[idx] = val; c_idx = 1; }
            else { p_mb[idx] = val; c_idx = 2; }

            if (c_idx == 1) p_gint[idx] = val;
            else {
                float gl = sample_mirror(norm_wb, img_w, img_h, y, x - 1), gr = sample_mirror(norm_wb, img_w, img_h, y, x + 1);
                float gu = sample_mirror(norm_wb, img_w, img_h, y - 1, x), gd = sample_mirror(norm_wb, img_w, img_h, y + 1, x);
                float bl = sample_mirror(norm_wb, img_w, img_h, y, x - 2), br = sample_mirror(norm_wb, img_w, img_h, y, x + 2);
                float bu = sample_mirror(norm_wb, img_w, img_h, y - 2, x), bd = sample_mirror(norm_wb, img_w, img_h, y + 2, x);
                float dh = fabsf(bl - br) + 1e-4f, dv = fabsf(bu - bd) + 1e-4f;
                p_gint[idx] = (dv * 0.5f * (gl + gr) + dh * 0.5f * (gu + gd)) / (dh + dv);
            }
            float var = rn * rn + shot_slope[c_idx] * iso_ratio * vpos;
            float sig = sqrtf(var > 1e-10f ? var : 1e-10f) * 10.0f;
            p_sig[idx] = sig > 1.5f ? 1.5f : sig;
        }
    }
}

static void build_hann_window(float *win, int sz) {
    for (int y = 0; y < sz; y++) {
        float wy = fmaxf(0.001f, 0.5f * (1.0f - cosf(2.0f * (float)M_PI * y / (float)(sz - 1))));
        for (int x = 0; x < sz; x++) {
            float wx = fmaxf(0.001f, 0.5f * (1.0f - cosf(2.0f * (float)M_PI * x / (float)(sz - 1))));
            win[(size_t)y * sz + x] = wy * wx;
        }
    }
}

static void decode_bayer_offsets(unsigned int filters, int *r_dy, int *r_dx, int *g1_dy, int *g1_dx, int *g2_dy, int *g2_dx, int *b_dy, int *b_dx) {
    *r_dy = 0; *r_dx = 0; *g1_dy = 0; *g1_dx = 1; *g2_dy = 1; *g2_dx = 0; *b_dy = 1; *b_dx = 1;
    if (!filters) return;
    int g_cnt = 0;
    for (int dy = 0; dy < 2; dy++) {
        for (int dx = 0; dx < 2; dx++) {
            int c = (filters >> (((dy << 1) + dx) << 1)) & 3;
            if (c == 0) { *r_dy = dy; *r_dx = dx; }
            else if (c == 2) { *b_dy = dy; *b_dx = dx; }
            else if (g_cnt++ == 0) { *g1_dy = dy; *g1_dx = dx; }
            else { *g2_dy = dy; *g2_dx = dx; }
        }
    }
}

static int run_tile_batch_cpu(const char *onnx_path, const float *in_buf, float *out_buf, int batch, int tile) {
    const OrtApi *ort = OrtGetApiBase()->GetApi(ORT_API_VERSION);
    if (!ort) return 0;
    OrtEnv *env = NULL; OrtSessionOptions *opts = NULL; OrtSession *sess = NULL; OrtMemoryInfo *mem = NULL;
    if (ort->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "PD_CPU", &env)) return 0;
    ort->CreateSessionOptions(&opts);
    ort->SetSessionGraphOptimizationLevel(opts, ORT_ENABLE_ALL);
    ort->SetIntraOpNumThreads(opts, 0);
    if (ort->CreateSession(env, onnx_path, opts, &sess)) { ort->ReleaseSessionOptions(opts); ort->ReleaseEnv(env); return 0; }
    ort->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &mem);
    int64_t dims[4] = {batch, 6, tile, tile};
    size_t nelems = (size_t)batch * tile * tile;
    OrtValue *in_t = NULL, *out_t = NULL;
    ort->CreateTensorWithDataAsOrtValue(mem, (void *)in_buf, nelems * 6 * sizeof(float), dims, 4, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &in_t);
    const char *in_n[] = {"input"}, *out_n[] = {"output"};
    OrtStatus *st = ort->Run(sess, NULL, in_n, (const OrtValue *const *)&in_t, 1, out_n, 1, &out_t);
    int ok = 0;
    if (!st && out_t) {
        float *od = NULL;
        ort->GetTensorMutableData(out_t, (void **)&od);
        if (od) { memcpy(out_buf, od, nelems * sizeof(float)); ok = 1; }
    }
    if (st) ort->ReleaseStatus(st);
    if (out_t) ort->ReleaseValue(out_t);
    if (in_t) ort->ReleaseValue(in_t);
    ort->ReleaseMemoryInfo(mem); ort->ReleaseSession(sess); ort->ReleaseSessionOptions(opts); ort->ReleaseEnv(env);
    return ok;
}

int ps_onnx_denoise_bayer(
    const char *onnx_path, const char *profile_path, uint16_t *bayer_data, int width, int height,
    unsigned int filters, float black_level, float white_level, float iso,
    double strength, double detail_preserve, int use_gpu
) {
    if (!onnx_path || !bayer_data || width < 64 || height < 64) return 0;
    g_ai_prog = 0.05f;
    int gpu_ready = 0;
    if (use_gpu) {
        pthread_mutex_lock(&g_worker_mtx);
        gpu_ready = ensure_gpu_worker(onnx_path);
        pthread_mutex_unlock(&g_worker_mtx);
    }

    float rn_base, rn_slope, shot_slope[3];
    load_pdcal_json(profile_path, &rn_base, &rn_slope, shot_slope);

    size_t npix = (size_t)width * height;
    float scale = fmaxf(1.0f, white_level - black_level);
    float *norm = (float *)malloc(npix * sizeof(float));
    float *acc  = (float *)calloc(npix, sizeof(float));
    float *wsum = (float *)calloc(npix, sizeof(float));
    if (!norm || !acc || !wsum) { free(norm); free(acc); free(wsum); return 0; }

    int r_dy, r_dx, g1_dy, g1_dx, g2_dy, g2_dx, b_dy, b_dx;
    decode_bayer_offsets(filters, &r_dy, &r_dx, &g1_dy, &g1_dx, &g2_dy, &g2_dx, &b_dy, &b_dx);
    float wb[3] = {1.8f, 1.0f, 1.5f};
    float iso_ratio = fmaxf(0.25f, iso / 100.0f);
    uint64_t rhash = compute_bayer_hash(bayer_data, npix);
    int cache_hit = 0;

    pthread_mutex_lock(&g_cache_mtx);
    if (g_raw_cache.norm && g_raw_cache.acc && g_raw_cache.wsum &&
        g_raw_cache.width == width && g_raw_cache.height == height &&
        g_raw_cache.filters == filters && fabsf(g_raw_cache.iso - iso) < 0.5f &&
        fabsf(g_raw_cache.black_level - black_level) < 0.5f &&
        fabsf(g_raw_cache.white_level - white_level) < 0.5f &&
        g_raw_cache.raw_hash == rhash && strcmp(g_raw_cache.onnx_path, onnx_path) == 0) {
        memcpy(norm, g_raw_cache.norm, npix * sizeof(float));
        memcpy(acc,  g_raw_cache.acc,  npix * sizeof(float));
        memcpy(wsum, g_raw_cache.wsum, npix * sizeof(float));
        wb[0] = g_raw_cache.wb[0]; wb[1] = g_raw_cache.wb[1]; wb[2] = g_raw_cache.wb[2];
        cache_hit = 1;
    }
    pthread_mutex_unlock(&g_cache_mtx);

    if (!cache_hit) {

    double sum_c[3] = {0.0, 0.0, 0.0}; size_t cnt_c[3] = {0, 0, 0};
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
            size_t i = (size_t)y * width + x;
            float v = fminf(1.5f, fmaxf(-0.05f, ((float)bayer_data[i] - black_level) / scale));
            norm[i] = v;
            if (v > 0.005f && v < 0.85f) {
                int c = ((y & 1) == r_dy && (x & 1) == r_dx) ? 0 : (((y & 1) == b_dy && (x & 1) == b_dx) ? 2 : 1);
                sum_c[c] += v; cnt_c[c]++;
            }
        }
    }
    if (cnt_c[0] > 100 && cnt_c[1] > 100 && cnt_c[2] > 100) {
        double mg = sum_c[1] / (double)cnt_c[1];
        wb[0] = fminf(3.5f, fmaxf(0.6f, (float)(mg / (sum_c[0] / (double)cnt_c[0]))));
        wb[2] = fminf(3.5f, fmaxf(0.6f, (float)(mg / (sum_c[2] / (double)cnt_c[2]))));
    }
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
            int c = ((y & 1) == r_dy && (x & 1) == r_dx) ? 0 : (((y & 1) == b_dy && (x & 1) == b_dx) ? 2 : 1);
            norm[(size_t)y * width + x] *= wb[c];
        }
    }

    float rn = rn_base + rn_slope * sqrtf(iso_ratio);
    int tile = 256, step = 192, max_batch = gpu_ready ? 6 : 4;
    size_t tile_elems = (size_t)tile * tile;
    float *win = (float *)malloc(tile_elems * sizeof(float));
    float *in_buf = (float *)malloc((size_t)max_batch * 6 * tile_elems * sizeof(float));
    float *out_buf = (float *)malloc((size_t)max_batch * tile_elems * sizeof(float));
    int *bx = (int *)malloc((size_t)max_batch * sizeof(int)), *by = (int *)malloc((size_t)max_batch * sizeof(int));
    if (!win || !in_buf || !out_buf || !bx || !by) {
        free(win); free(in_buf); free(out_buf); free(bx); free(by);
        free(norm); free(acc); free(wsum);
        return 0;
    }
    build_hann_window(win, tile);

    int ny = (height <= tile) ? 1 : ((height - tile + step - 1) / step + 1);
    int nx = (width <= tile)  ? 1 : ((width  - tile + step - 1) / step + 1);
    int total_tiles = ny * nx, cur_b = 0;

    for (int tid = 0; tid < total_tiles; tid++) {
        int y0 = (tid / nx) * step, x0 = (tid % nx) * step;
        if (y0 + tile > height && height >= tile) y0 = height - tile;
        if (x0 + tile > width  && width  >= tile) x0 = width  - tile;
        y0 &= ~1; x0 &= ~1;
        by[cur_b] = y0; bx[cur_b] = x0;
        fill_6ch_1x1_tile(norm, width, height, y0, x0, tile, r_dy, r_dx, g1_dy, g1_dx, g2_dy, g2_dx, rn, shot_slope, iso_ratio, in_buf + (size_t)cur_b * 6 * tile_elems);
        if (++cur_b == max_batch || tid + 1 == total_tiles) {
            int batch_ok = 0;
            if (gpu_ready) {
                pthread_mutex_lock(&g_worker_mtx);
                if (ensure_gpu_worker(onnx_path)) {
                    uint32_t hdr[5] = {2, (uint32_t)cur_b, 6, (uint32_t)tile, (uint32_t)tile};
                    size_t in_bytes = (size_t)cur_b * 6 * tile_elems * sizeof(float);
                    size_t out_bytes = (size_t)cur_b * tile_elems * sizeof(float);
                    if (write_all(g_w_in, hdr, sizeof(hdr)) && write_all(g_w_in, in_buf, in_bytes) && read_all(g_w_out, out_buf, out_bytes)) batch_ok = 1;
                }
                pthread_mutex_unlock(&g_worker_mtx);
            }
            if (!batch_ok) batch_ok = run_tile_batch_cpu(onnx_path, in_buf, out_buf, cur_b, tile);
            if (!batch_ok) {
                free(win); free(in_buf); free(out_buf); free(bx); free(by);
                free(norm); free(acc); free(wsum);
                return 0;
            }
            if (batch_ok) {
                for (int b = 0; b < cur_b; b++) {
                    const float *tout = out_buf + (size_t)b * tile_elems;
                    for (int ty = 0; ty < tile && (by[b] + ty) < height; ty++) {
                        for (int tx = 0; tx < tile && (bx[b] + tx) < width; tx++) {
                            size_t ti = (size_t)ty * tile + tx, ii = (size_t)(by[b] + ty) * width + (bx[b] + tx);
                            acc[ii] += tout[ti] * win[ti]; wsum[ii] += win[ti];
                        }
                    }
                }
            }
            cur_b = 0;
            g_ai_prog = 0.05f + 0.60f * ((float)(tid + 1) / (float)(total_tiles > 0 ? total_tiles : 1));
        }
    }
    g_ai_prog = 0.64f;

        pthread_mutex_lock(&g_cache_mtx);
        free_raw_cache_locked();
        g_raw_cache.norm = (float *)malloc(npix * sizeof(float));
        g_raw_cache.acc  = (float *)malloc(npix * sizeof(float));
        g_raw_cache.wsum = (float *)malloc(npix * sizeof(float));
        if (g_raw_cache.norm && g_raw_cache.acc && g_raw_cache.wsum) {
            snprintf(g_raw_cache.onnx_path, sizeof(g_raw_cache.onnx_path), "%s", onnx_path);
            g_raw_cache.width = width; g_raw_cache.height = height;
            g_raw_cache.filters = filters; g_raw_cache.black_level = black_level;
            g_raw_cache.white_level = white_level; g_raw_cache.iso = iso;
            g_raw_cache.raw_hash = rhash;
            g_raw_cache.wb[0] = wb[0]; g_raw_cache.wb[1] = wb[1]; g_raw_cache.wb[2] = wb[2];
            memcpy(g_raw_cache.norm, norm, npix * sizeof(float));
            memcpy(g_raw_cache.acc,  acc,  npix * sizeof(float));
            memcpy(g_raw_cache.wsum, wsum, npix * sizeof(float));
        } else {
            free_raw_cache_locked();
        }
        pthread_mutex_unlock(&g_cache_mtx);
        free(win); free(in_buf); free(out_buf); free(bx); free(by);
    }

    float str = fminf(1.0f, fmaxf(0.0f, strength));
    float det = fminf(1.0f, fmaxf(0.0f, detail_preserve));

    float *y_orig   = (float *)malloc(npix * sizeof(float));
    float *b2       = (float *)malloc(npix * sizeof(float));
    float *ai_clean = (float *)malloc(npix * sizeof(float));
    if (!y_orig || !b2 || !ai_clean) {
        free(y_orig); free(b2); free(ai_clean);
        free(norm); free(acc); free(wsum);
        return 0;
    }

    #pragma omp parallel for schedule(static)
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
            size_t idx = (size_t)y * width + x;
            y_orig[idx] = log1pf(fmaxf(0.0f, norm[idx]) * 128.0f);
        }
    }

    /* Linearni barevny zamek na stejnem Bayer kanalu (nulovy fialovy posun ve stinech) */
    #pragma omp parallel for schedule(static)
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
            size_t idx = (size_t)y * width + x;
            int c = ((y & 1) == r_dy && (x & 1) == r_dx) ? 0 : (((y & 1) == b_dy && (x & 1) == b_dx) ? 2 : 1);
            float ov = norm[idx];
            float dv = (wsum[idx] > 1e-6f) ? (acc[idx] / wsum[idx]) : ov;

            /* Edge-aware lokalni prumer v linearnim prostoru (stejnobarevne okoli 4px) */
            float sum_o = ov * 2.0f, sum_d = dv * 2.0f, w_tot = 2.0f;
            const int offs[8][2] = {{-4,0},{4,0},{0,-4},{0,4},{-4,-4},{4,-4},{-4,4},{4,4}};
            for (int k = 0; k < 8; k++) {
                int sy = y + offs[k][0], sx = x + offs[k][1];
                float yo = sample_mirror(norm, width, height, sy, sx);
                float ws = sample_mirror(wsum, width, height, sy, sx);
                float yd = sample_mirror(acc,  width, height, sy, sx) / (ws > 1e-6f ? ws : 1.0f);
                float diff = fabsf(yd - dv);
                float w = 1.0f / (1.0f + (diff * diff) * 4000.0f);
                sum_o += yo * w; sum_d += yd * w; w_tot += w;
            }
            float dv_locked = dv + ((sum_o / w_tot) - (sum_d / w_tot));

            /* Potlaceni 2x2 / 4x4 blokove mrizky ve vsech 4 kanalech (R, G1, G2, B) */
            float wsum_c = wsum[idx] > 1e-6f ? wsum[idx] : 1.0f;
            float corr = (sum_o / w_tot) - (sum_d / w_tot);
            float nb_sum = 0.0f, nb_w = 0.0f;
            const int b_offs[8][2] = {{-2,0},{2,0},{0,-2},{0,2},{-2,-2},{2,-2},{-2,2},{2,2}};
            for (int k = 0; k < 8; k++) {
                int by2 = y + b_offs[k][0], bx2 = x + b_offs[k][1];
                float wsb = sample_mirror(wsum, width, height, by2, bx2);
                float nb = sample_mirror(acc, width, height, by2, bx2) / (wsb > 1e-6f ? wsb : 1.0f);
                float df = fabsf(nb - dv);
                float w = 1.0f / (1.0f + (df * df) * 18000.0f);
                nb_sum += nb * w; nb_w += w;
            }
            if (c == 1) {
                float g1 = sample_mirror(acc, width, height, y - 1, x - 1) / fmaxf(1e-6f, sample_mirror(wsum, width, height, y - 1, x - 1));
                float g2 = sample_mirror(acc, width, height, y + 1, x + 1) / fmaxf(1e-6f, sample_mirror(wsum, width, height, y + 1, x + 1));
                float g3 = sample_mirror(acc, width, height, y - 1, x + 1) / fmaxf(1e-6f, sample_mirror(wsum, width, height, y - 1, x + 1));
                float g4 = sample_mirror(acc, width, height, y + 1, x - 1) / fmaxf(1e-6f, sample_mirror(wsum, width, height, y + 1, x - 1));
                float g_diag = 0.25f * (g1 + g2 + g3 + g4);
                float df_g = fabsf(g_diag - dv);
                float wg = 2.0f / (1.0f + (df_g * df_g) * 18000.0f);
                nb_sum += g_diag * wg; nb_w += wg;
            }
            dv_locked = 0.75f * dv_locked + 0.25f * ((nb_sum / nb_w) + corr);
            ai_clean[idx] = log1pf(fmaxf(0.0f, dv_locked) * 128.0f);
        }
    }

    /* G1/G2 Green-Equilibration v hladkych plochach (vyrovna sude a liche zelene radky bez ztraty ostrosti) */
    if (str > 0.05f) {
        float *g_eq_buf = (float *)malloc(npix * sizeof(float));
        if (g_eq_buf) {
            memcpy(g_eq_buf, ai_clean, npix * sizeof(float));
            float eq_w = fminf(0.45f, str * 0.45f);
            #pragma omp parallel for schedule(static)
            for (int y = 0; y < height; y++) {
                for (int x = 0; x < width; x++) {
                    size_t idx = (size_t)y * width + x;
                    int c = ((y & 1) == r_dy && (x & 1) == r_dx) ? 0 : (((y & 1) == b_dy && (x & 1) == b_dx) ? 2 : 1);
                    if (c != 1) continue;
                    float gc = ai_clean[idx];
                    float g1 = sample_mirror(ai_clean, width, height, y - 1, x - 1);
                    float g2 = sample_mirror(ai_clean, width, height, y - 1, x + 1);
                    float g3 = sample_mirror(ai_clean, width, height, y + 1, x - 1);
                    float g4 = sample_mirror(ai_clean, width, height, y + 1, x + 1);
                    float g_diag = 0.25f * (g1 + g2 + g3 + g4);
                    float diff = fabsf(gc - g_diag);
                    /* Aktivni jen v hladkych plochach (pod prahem hrany 0.035f) */
                    float flat_mask = 1.0f / (1.0f + diff * diff * 3500.0f);
                    g_eq_buf[idx] = gc + (g_diag - gc) * (eq_w * flat_mask);
                }
            }
            memcpy(ai_clean, g_eq_buf, npix * sizeof(float));
            free(g_eq_buf);
        }
    }

    g_ai_prog = 0.67f;
    /* Souvisly 2D Separabilni Edge-Preserving Chroma Denoise (nulova struktura platna, ciste plochy) */
    if (str > 0.01f) {
        float *g_guide = (float *)malloc(npix * sizeof(float));
        float *cd_raw  = (float *)malloc(npix * sizeof(float));
        float *cd_tmp  = (float *)malloc(npix * sizeof(float));
        if (!g_guide || !cd_raw || !cd_tmp) {
            free(cd_tmp); free(cd_raw); free(g_guide);
            free(norm); free(acc); free(wsum); free(ai_clean); free(y_orig);
            g_ai_prog = 0.0f;
            return 0;
        }
        if (g_guide && cd_raw && cd_tmp) {
            #pragma omp parallel for schedule(static)
            for (int y = 0; y < height; y++) {
                for (int x = 0; x < width; x++) {
                    size_t idx = (size_t)y * width + x;
                    int c = ((y & 1) == r_dy && (x & 1) == r_dx) ? 0 : (((y & 1) == b_dy && (x & 1) == b_dx) ? 2 : 1);
                    if (c == 1) {
                        g_guide[idx] = ai_clean[idx];
                        cd_raw[idx]  = 0.0f;
                    } else {
                        float gl = sample_mirror(ai_clean, width, height, y, x - 1);
                        float gr = sample_mirror(ai_clean, width, height, y, x + 1);
                        float gu = sample_mirror(ai_clean, width, height, y - 1, x);
                        float gd = sample_mirror(ai_clean, width, height, y + 1, x);
                        float dh = gl - gr, dv = gu - gd;
                        float wh = 1.0f / (1.0f + dh * dh * 250.0f);
                        float wv = 1.0f / (1.0f + dv * dv * 250.0f);
                        g_guide[idx] = (0.5f * (gl + gr) * wh + 0.5f * (gu + gd) * wv) / (wh + wv);
                        cd_raw[idx]  = ai_clean[idx] - g_guide[idx];
                    }
                }
            }
            /* Průchod 1: Vodorovny souvisly filtr nad stejnym barevnym kanalem (krok 2 px, +/- 14 px) */
            #pragma omp parallel for schedule(static)
            for (int y = 0; y < height; y++) {
                for (int x = 0; x < width; x++) {
                    size_t idx = (size_t)y * width + x;
                    int c = ((y & 1) == r_dy && (x & 1) == r_dx) ? 0 : (((y & 1) == b_dy && (x & 1) == b_dx) ? 2 : 1);
                    if (c == 1) { cd_tmp[idx] = 0.0f; continue; }
                    float gc = g_guide[idx];
                    float sum = cd_raw[idx], wsum = 1.0f;
                    for (int dx = -14; dx <= 14; dx += 2) {
                        if (dx == 0) continue;
                        int nx = x + dx;
                        if (nx < 0) nx = -nx; else if (nx >= width) nx = 2 * width - 2 - nx;
                        if (nx < 0) nx = 0; else if (nx >= width) nx = width - 1;
                        size_t nidx = (size_t)y * width + nx;
                        float dl = g_guide[nidx] - gc;
                        float w = expf(-(dl * dl) * 32.0f);
                        sum += cd_raw[nidx] * w; wsum += w;
                    }
                    cd_tmp[idx] = sum / wsum;
                }
            }
            /* Průchod 2: Svisly souvisly filtr -> plna 2D oblast 28x28 px bez mezer a bez mrizky */
            float c_strength = fminf(0.99f, fminf(1.0f, str * 2.2f) * (0.75f + 0.24f * fminf(1.0f, sqrtf(iso_ratio / 16.0f))));
            #pragma omp parallel for schedule(static)
            for (int y = 0; y < height; y++) {
                for (int x = 0; x < width; x++) {
                    size_t idx = (size_t)y * width + x;
                    int c = ((y & 1) == r_dy && (x & 1) == r_dx) ? 0 : (((y & 1) == b_dy && (x & 1) == b_dx) ? 2 : 1);
                    if (c == 1) continue;
                    float gc = g_guide[idx];
                    float sum = cd_tmp[idx], wsum = 1.0f;
                    for (int dy = -14; dy <= 14; dy += 2) {
                        if (dy == 0) continue;
                        int ny = y + dy;
                        if (ny < 0) ny = -ny; else if (ny >= height) ny = 2 * height - 2 - ny;
                        if (ny < 0) ny = 0; else if (ny >= height) ny = height - 1;
                        size_t nidx = (size_t)ny * width + x;
                        float dl = g_guide[nidx] - gc;
                        float w = expf(-(dl * dl) * 32.0f);
                        sum += cd_tmp[nidx] * w; wsum += w;
                    }
                    float cd_clean = sum / wsum;
                    ai_clean[idx] = gc + cd_raw[idx] * (1.0f - c_strength) + cd_clean * c_strength;

                    float g_orig_loc = 0.25f * (
                        sample_mirror(y_orig, width, height, y - 1, x) + sample_mirror(y_orig, width, height, y + 1, x) +
                        sample_mirror(y_orig, width, height, y, x - 1) + sample_mirror(y_orig, width, height, y, x + 1));
                    float orig_cd = y_orig[idx] - g_orig_loc;
                    y_orig[idx] = g_orig_loc + orig_cd * (1.0f - c_strength) + cd_clean * c_strength;
                }
            }
        }
        free(cd_tmp);
        free(cd_raw);
        free(g_guide);
    }

    g_ai_prog = 0.70f;
    /* Izotropni (vsesmerovy) Bilateral Edge-Stopping Detail Boost bez krizove mrizky */
    #pragma omp parallel for schedule(static)
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
            size_t idx = (size_t)y * width + x;
            int c = ((y & 1) == r_dy && (x & 1) == r_dx) ? 0 : (((y & 1) == b_dy && (x & 1) == b_dx) ? 2 : 1);
            float yc = ai_clean[idx];
            float sum_b = yc * 2.2f, sum_w = 2.2f;
            if (c == 1) {
                /* Zeleny kanal: 4 blizke diagonaly (1.41 px) + 4 ortogonalni (2.0 px) = izotropni kruh */
                const int g_offs[8][2] = {{-1,-1},{1,-1},{-1,1},{1,1},{-2,0},{2,0},{0,-2},{0,2}};
                for (int k = 0; k < 8; k++) {
                    float nb = sample_mirror(ai_clean, width, height, y + g_offs[k][0], x + g_offs[k][1]);
                    float dl = nb - yc;
                    float w = expf(-(dl * dl) * 5.0f) * (k < 4 ? 1.00f : 0.55f);
                    sum_b += nb * w; sum_w += w;
                }
            } else {
                /* R a B kanal: euklidovsky vyvazeny kruh (2.0 px a 2.83 px) */
                const int rb_offs[8][2] = {{-2,0},{2,0},{0,-2},{0,2},{-2,-2},{2,-2},{-2,2},{2,2}};
                for (int k = 0; k < 8; k++) {
                    float nb = sample_mirror(ai_clean, width, height, y + rb_offs[k][0], x + rb_offs[k][1]);
                    float dl = nb - yc;
                    float w = expf(-(dl * dl) * 5.0f) * (k < 4 ? 0.78f : 0.61f);
                    sum_b += nb * w; sum_w += w;
                }
            }
            b2[idx] = sum_b / sum_w;
        }
    }

    #pragma omp parallel for schedule(static)
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
            size_t idx = (size_t)y * width + x;
            int c = ((y & 1) == r_dy && (x & 1) == r_dx) ? 0 : (((y & 1) == b_dy && (x & 1) == b_dx) ? 2 : 1);

            /* Cista fazove sjednocena pyramida nad vycistenym ai_clean (zadny navrat sumu z y_orig!) */
            float ai_lum_c = ai_clean[idx];
            float n_n = sample_mirror(ai_clean, width, height, y - 2, x), n_s = sample_mirror(ai_clean, width, height, y + 2, x);
            float n_w = sample_mirror(ai_clean, width, height, y, x - 2), n_e = sample_mirror(ai_clean, width, height, y, x + 2);
            float n_nw = sample_mirror(ai_clean, width, height, y - 2, x - 2), n_ne = sample_mirror(ai_clean, width, height, y - 2, x + 2);
            float n_sw = sample_mirror(ai_clean, width, height, y + 2, x - 2), n_se = sample_mirror(ai_clean, width, height, y + 2, x + 2);
            float lp_fine = (2.0f * (n_n + n_s + n_w + n_e) + (n_nw + n_ne + n_sw + n_se)) / 12.0f;
            float lp_med  = 0.25f * (sample_mirror(ai_clean, width, height, y - 4, x) + sample_mirror(ai_clean, width, height, y + 4, x) +
                                     sample_mirror(ai_clean, width, height, y, x - 4) + sample_mirror(ai_clean, width, height, y, x + 4));
            float d_fine = ai_lum_c - lp_fine, d_med = lp_fine - lp_med;
            if (c != 1) {
                /* Green-guided high-frequency prenos (2x vyssi rozliseni G kanalu pro R/B detaily oka a zobaku) */
                float gc = 0.25f * (sample_mirror(ai_clean, width, height, y - 1, x) + sample_mirror(ai_clean, width, height, y + 1, x) +
                                    sample_mirror(ai_clean, width, height, y, x - 1) + sample_mirror(ai_clean, width, height, y, x + 1));
                float glp = 0.25f * (sample_mirror(ai_clean, width, height, y - 3, x) + sample_mirror(ai_clean, width, height, y + 3, x) +
                                     sample_mirror(ai_clean, width, height, y, x - 3) + sample_mirror(ai_clean, width, height, y, x + 3));
                d_fine = 0.55f * d_fine + 0.45f * (gc - glp);
            }
            float l_min = ai_lum_c, l_max = ai_lum_c;
            const float nbrs[8] = {n_n, n_s, n_w, n_e, n_nw, n_ne, n_sw, n_se};
            for (int k = 0; k < 8; k++) { if (nbrs[k] < l_min) l_min = nbrs[k]; if (nbrs[k] > l_max) l_max = nbrs[k]; }
            float y_lin_est = fmaxf(0.0f, expm1f(ai_lum_c) / 128.0f);
            float var_true  = fabsf(rn_base) + fabsf(rn_slope) * iso_ratio + fabsf(shot_slope[c]) * iso_ratio * y_lin_est;
            /* Vyvazena krivka prahu: nezabiji kresbu ve stinech (bunda, hlava), ale chrani hladke pozadi */
            float y_ref     = fmaxf(y_lin_est, 0.065f);
            float sig_log   = (128.0f * sqrtf(fmaxf(1e-9f, var_true)) * 0.22f) / (1.0f + y_ref * 128.0f);
            sig_log         = fminf(sig_log, 0.042f);
            float span      = l_max - l_min;
            float is_true_edge = fminf(1.0f, fmaxf(0.0f, (span - sig_log * 1.3f) / fmaxf(0.01f, sig_log * 2.0f)));
            float noise_thr = fmaxf(0.009f, sig_log * (1.15f - 0.65f * is_true_edge));
            float mag_f = fmaxf(0.0f, fabsf(d_fine) - noise_thr * 0.95f);
            float mag_m = fmaxf(0.0f, fabsf(d_med)  - noise_thr * 1.25f);
            float boost = (det * fminf(1.0f, str * 2.5f)) * (6.20f * (d_fine >= 0.0f ? mag_f : -mag_f) + 2.40f * (d_med >= 0.0f ? mag_m : -mag_m));
            float base_log = y_orig[idx] * (1.0f - str) + ai_lum_c * str;
            float margin = 0.012f + 0.025f * det;
            float out_log = fminf(fmaxf(base_log, l_max + margin), fmaxf(fminf(base_log, l_min - margin), base_log + boost));
            float out_wb  = out_log > 0.0f ? expm1f(out_log) / 128.0f : 0.0f;
            float out_u16 = (out_wb / wb[c]) * scale + black_level;
            bayer_data[idx] = (uint16_t)(out_u16 < 0.0f ? 0.0f : (out_u16 > 65535.0f ? 65535.0f : out_u16 + 0.5f));
        }
    }

    free(ai_clean); free(y_orig); free(b2);
    free(norm); free(acc); free(wsum);
    g_ai_prog = 0.72f;
    return 1;
}
