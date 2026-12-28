#define CL_TARGET_OPENCL_VERSION 120
#include <CL/cl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <pthread.h>
#include "pl_opencl.h"
#include "pl_math_shared_embed.h"
static pthread_mutex_t g_cl_mtx = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t g_cl_init_mtx = PTHREAD_MUTEX_INITIALIZER;

static bool g_cl_user_enabled = true, g_cl_ready = false, g_cl_tried = false;
static __thread bool g_frame_resident = false;
static __thread int g_res_w = 0, g_res_h = 0;
static char g_cl_name[128] = "CPU (OpenMP)";
static cl_context g_ctx = NULL;
static cl_command_queue g_queue = NULL;
static cl_program g_prog = NULL;
static cl_kernel g_kern_tone = NULL;
static cl_mem g_vram_img = NULL, g_vram_mask = NULL;
static size_t g_vram_img_bytes = 0, g_vram_mask_bytes = 0;

static const char *CL_KERNEL_SRC =
"__kernel void pl_tone_kernel(__global float4 *img, __global const float *mask_map, int has_mask, int w, int h,\n"
"    int exp_on, float exp_mul, float exp_black, float exp_hi, float exp_sh,\n"
"    int agx_on, float agx_con, float agx_w_ev, float agx_b_ev, float agx_punch, float agx_sh,\n"
"    int cb_on, float cb_vib, float cb_sat, float cb_sh_w, float cb_hi_w) {\n"
"    int x = get_global_id(0), y = get_global_id(1);\n"
"    if (x >= w || y >= h) return;\n"
"    int idx = y * w + x;\n"
"    float4 px = img[idx];\n"
"    float mw = (has_mask != 0) ? clamp(mask_map[idx], 0.0f, 1.0f) : 1.0f;\n"
"    float r = px.x, g = px.y, b = px.z;\n"
"    pl_eval_tone_pixel_shared(&r, &g, &b, mw, exp_on, exp_mul, exp_black, exp_hi, exp_sh,\n"
"        agx_on, agx_con, agx_w_ev, agx_b_ev, agx_punch, agx_sh, cb_on, cb_vib, cb_sat, cb_sh_w, cb_hi_w);\n"
"    img[idx] = (float4)(r, g, b, px.w);\n"
"}\n";

static void pl_cl_prebuild_all(cl_device_id dev);
static bool pl_cl_init_locked(void) {
    if (g_cl_ready) return true;
    if (g_cl_tried) return false;
    g_cl_tried = true;
    cl_uint n = 0; if (clGetPlatformIDs(0, NULL, &n) != CL_SUCCESS || n == 0) return false;
    cl_platform_id plats[8]; if (n > 8) n = 8; clGetPlatformIDs(n, plats, NULL);
    cl_device_id dev = NULL;
    for (cl_uint i = 0; i < n; i++) {
        char pname[128] = {0};
        clGetPlatformInfo(plats[i], CL_PLATFORM_NAME, sizeof(pname) - 1, pname, NULL);
        if (strstr(pname, "NVIDIA") || strstr(pname, "AMD") || strstr(pname, "Intel")) {
            if (clGetDeviceIDs(plats[i], CL_DEVICE_TYPE_GPU, 1, &dev, NULL) == CL_SUCCESS && dev) break;
        }
    }
    if (!dev) {
        for (cl_uint i = 0; i < n; i++) if (clGetDeviceIDs(plats[i], CL_DEVICE_TYPE_GPU, 1, &dev, NULL) == CL_SUCCESS && dev) break;
    }
    if (!dev) return false;
    cl_int err = 0; g_ctx = clCreateContext(NULL, 1, &dev, NULL, NULL, &err); if (!g_ctx || err != CL_SUCCESS) return false;
    g_queue = clCreateCommandQueue(g_ctx, dev, 0, &err); if (!g_queue || err != CL_SUCCESS) return false;
    const char *srcs[2] = { PL_MATH_SHARED_SRC, CL_KERNEL_SRC }; g_prog = clCreateProgramWithSource(g_ctx, 2, srcs, NULL, &err);
    if (!g_prog || clBuildProgram(g_prog, 1, &dev, NULL, NULL, NULL) != CL_SUCCESS) { if (g_prog) clReleaseProgram(g_prog); clReleaseCommandQueue(g_queue); clReleaseContext(g_ctx); g_prog = NULL; g_queue = NULL; g_ctx = NULL; return false; }
    g_kern_tone = clCreateKernel(g_prog, "pl_tone_kernel", &err); if (!g_kern_tone || err != CL_SUCCESS) { clReleaseProgram(g_prog); clReleaseCommandQueue(g_queue); clReleaseContext(g_ctx); g_prog = NULL; g_queue = NULL; g_ctx = NULL; return false; }
    pl_cl_prebuild_all(dev);
    char dname[110] = {0}; clGetDeviceInfo(dev, CL_DEVICE_NAME, sizeof(dname) - 1, dname, NULL);
    snprintf(g_cl_name, sizeof(g_cl_name), "OpenCL GPU: %s", dname); g_cl_ready = true; return true;
}
bool pl_cl_init(void) {
    pthread_mutex_lock(&g_cl_init_mtx);
    bool r = pl_cl_init_locked();
    pthread_mutex_unlock(&g_cl_init_mtx);
    return r;
}
void pl_cl_release_buffers(void) {
    pthread_mutex_lock(&g_cl_mtx);
    if (g_vram_img) { clReleaseMemObject(g_vram_img); g_vram_img = NULL; g_vram_img_bytes = 0; }
    if (g_vram_mask) { clReleaseMemObject(g_vram_mask); g_vram_mask = NULL; g_vram_mask_bytes = 0; }
    { if (g_queue) clFinish(g_queue); pthread_mutex_unlock(&g_cl_mtx); }
}
void pl_cl_set_enabled(bool enabled) { g_cl_user_enabled = enabled; }
const char* pl_cl_device_name(void) { if (!g_cl_user_enabled) return "CPU (OpenMP)"; pl_cl_init(); return g_cl_name; }
bool pl_cl_is_available(void) { return g_cl_user_enabled && pl_cl_init(); }
static bool ensure_vram(size_t ib, size_t mb) {
    cl_int err = 0;
    if (!g_vram_img || g_vram_img_bytes < ib) { if (g_queue) clFinish(g_queue); if (g_vram_img) clReleaseMemObject(g_vram_img); g_vram_img = clCreateBuffer(g_ctx, CL_MEM_READ_WRITE, ib, NULL, &err); if (!g_vram_img || err != CL_SUCCESS) return false; g_vram_img_bytes = ib; }
    if (!g_vram_mask || g_vram_mask_bytes < mb) { if (g_queue) clFinish(g_queue); if (g_vram_mask) clReleaseMemObject(g_vram_mask); g_vram_mask = clCreateBuffer(g_ctx, CL_MEM_READ_ONLY, mb, NULL, &err); if (!g_vram_mask || err != CL_SUCCESS) return false; g_vram_mask_bytes = mb; }
    return true;
}

bool pl_cl_begin_frame(float *rgba, int w, int h) {
    if (!pl_cl_is_available() || !rgba || w <= 0 || h <= 0) return false;
    size_t ib = (size_t)w * h * 4 * sizeof(float), mb = (size_t)w * h * sizeof(float);
    if (pthread_mutex_trylock(&g_cl_mtx) != 0) return false;
    if (!ensure_vram(ib, mb) || clEnqueueWriteBuffer(g_queue, g_vram_img, CL_TRUE, 0, ib, rgba, 0, NULL, NULL) != CL_SUCCESS) {
        { if (g_queue) clFinish(g_queue); pthread_mutex_unlock(&g_cl_mtx); }
        return false;
    }
    g_frame_resident = true; g_res_w = w; g_res_h = h;
    return true;
}

bool pl_cl_end_frame(float *rgba, int w, int h) {
    if (!g_frame_resident) return false;
    size_t ib = (size_t)w * h * 4 * sizeof(float);
    bool ok = (rgba && w == g_res_w && h == g_res_h && clEnqueueReadBuffer(g_queue, g_vram_img, CL_TRUE, 0, ib, rgba, 0, NULL, NULL) == CL_SUCCESS);
    g_frame_resident = false; g_res_w = 0; g_res_h = 0;
    { if (g_queue) clFinish(g_queue); pthread_mutex_unlock(&g_cl_mtx); }
    return ok;
}

bool pl_cl_apply_masked_layer(float *rgba, const float *mask_map, int w, int h, int exp_on, float exp_mul, float exp_black, float exp_hi, float exp_sh, int agx_on, float agx_con, float agx_w_ev, float agx_b_ev, float agx_punch, float agx_sh, int cb_on, float cb_vib, float cb_sat, float cb_sh_w, float cb_hi_w) {
    if (!pl_cl_is_available() || !rgba || w <= 0 || h <= 0) return false;
    size_t ib = (size_t)w * h * 4 * sizeof(float), mb = (size_t)w * h * sizeof(float);
    bool res = (g_frame_resident && w == g_res_w && h == g_res_h);
    if (!res) {
        pthread_mutex_lock(&g_cl_mtx);
        if (!ensure_vram(ib, mb)) { pthread_mutex_unlock(&g_cl_mtx); return false; }
        if (clEnqueueWriteBuffer(g_queue, g_vram_img, CL_TRUE, 0, ib, rgba, 0, NULL, NULL) != CL_SUCCESS) { pthread_mutex_unlock(&g_cl_mtx); return false; }
    }
    int hm = (mask_map != NULL) ? 1 : 0;
    if (hm && clEnqueueWriteBuffer(g_queue, g_vram_mask, CL_TRUE, 0, mb, mask_map, 0, NULL, NULL) != CL_SUCCESS) { if (!res) pthread_mutex_unlock(&g_cl_mtx); return false; }
    int a = 0;
    clSetKernelArg(g_kern_tone, a++, sizeof(cl_mem), &g_vram_img); clSetKernelArg(g_kern_tone, a++, sizeof(cl_mem), &g_vram_mask);
    clSetKernelArg(g_kern_tone, a++, sizeof(int), &hm); clSetKernelArg(g_kern_tone, a++, sizeof(int), &w); clSetKernelArg(g_kern_tone, a++, sizeof(int), &h);
    clSetKernelArg(g_kern_tone, a++, sizeof(int), &exp_on); clSetKernelArg(g_kern_tone, a++, sizeof(float), &exp_mul); clSetKernelArg(g_kern_tone, a++, sizeof(float), &exp_black); clSetKernelArg(g_kern_tone, a++, sizeof(float), &exp_hi); clSetKernelArg(g_kern_tone, a++, sizeof(float), &exp_sh);
    clSetKernelArg(g_kern_tone, a++, sizeof(int), &agx_on); clSetKernelArg(g_kern_tone, a++, sizeof(float), &agx_con); clSetKernelArg(g_kern_tone, a++, sizeof(float), &agx_w_ev); clSetKernelArg(g_kern_tone, a++, sizeof(float), &agx_b_ev); clSetKernelArg(g_kern_tone, a++, sizeof(float), &agx_punch); clSetKernelArg(g_kern_tone, a++, sizeof(float), &agx_sh);
    clSetKernelArg(g_kern_tone, a++, sizeof(int), &cb_on); clSetKernelArg(g_kern_tone, a++, sizeof(float), &cb_vib); clSetKernelArg(g_kern_tone, a++, sizeof(float), &cb_sat); clSetKernelArg(g_kern_tone, a++, sizeof(float), &cb_sh_w); clSetKernelArg(g_kern_tone, a++, sizeof(float), &cb_hi_w);
    size_t gs[2] = { (size_t)w, (size_t)h };
    bool ok = (clEnqueueNDRangeKernel(g_queue, g_kern_tone, 2, NULL, gs, NULL, 0, NULL, NULL) == CL_SUCCESS);
    if (ok && !res) ok = (clEnqueueReadBuffer(g_queue, g_vram_img, CL_TRUE, 0, ib, rgba, 0, NULL, NULL) == CL_SUCCESS);
    if (!res) pthread_mutex_unlock(&g_cl_mtx);
    return ok;
}
bool pl_cl_run_tone_pipeline(float *rgba, int w, int h, const PlParams *p) {
    if (!p || p->exp_mask.type != 0 || p->exp_mask.param_enabled != 0 || p->agx_mask.type != 0 || p->agx_mask.param_enabled != 0 || p->cb_mask.type != 0 || p->cb_mask.param_enabled != 0) return false;
    return pl_cl_apply_masked_layer(rgba, NULL, w, h, p->exp_enabled ? 1 : 0, powf(2.0f, p->exp_ev), p->exp_black, p->exp_highlights, p->exp_shadows, p->agx_enabled ? 1 : 0, p->agx_contrast, p->agx_white_ev, p->agx_black_ev, p->agx_punch, p->agx_shoulder, p->cb_enabled ? 1 : 0, p->cb_vibrance, p->cb_saturation, p->cb_shadows_warm, p->cb_highlights_warm);
}

static cl_program g_prog_sp = NULL;
static cl_kernel g_k_bh = NULL, g_k_bv = NULL, g_k_sp = NULL;
static cl_mem g_vram_tmp = NULL, g_vram_blur = NULL;
static size_t g_vram_sp_bytes = 0;

static const char *CL_SPATIAL_SRC =
"inline float clampf_sp(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }\n"
"__kernel void pl_blur_h(__global const float4 *src, __global float4 *dst, int w, int h, int rad) {\n"
"    int y = get_global_id(0); if (y >= h) return;\n"
"    int row = y * w; float inv = 1.0f / (float)(2 * rad + 1);\n"
"    float4 acc = src[row] * (float)(rad + 1);\n"
"    for (int k = 1; k <= rad; k++) acc += src[row + min(k, w - 1)];\n"
"    for (int x = 0; x < w; x++) {\n"
"        dst[row + x] = acc * inv;\n"
"        acc += src[row + min(x + rad + 1, w - 1)] - src[row + max(x - rad, 0)];\n"
"    }\n"
"}\n"
"__kernel void pl_blur_v(__global const float4 *src, __global float4 *dst, int w, int h, int rad) {\n"
"    int x = get_global_id(0); if (x >= w) return;\n"
"    float inv = 1.0f / (float)(2 * rad + 1);\n"
"    float4 acc = src[x] * (float)(rad + 1);\n"
"    for (int k = 1; k <= rad; k++) acc += src[min(k, h - 1) * w + x];\n"
"    for (int y = 0; y < h; y++) {\n"
"        dst[y * w + x] = acc * inv;\n"
"        acc += src[min(y + rad + 1, h - 1) * w + x] - src[max(y - rad, 0) * w + x];\n"
"    }\n"
"}\n"
"__kernel void pl_spatial_kernel(__global float4 *img, __global const float4 *blur, __global const float *mask,\n"
"    int has_mask, int w, int h, int mode, float p1, float p2, float p3) {\n"
"    int x = get_global_id(0), y = get_global_id(1); if (x >= w || y >= h) return;\n"
"    int idx = y * w + x;\n"
"    float mw = has_mask ? clampf_sp(mask[idx], 0.0f, 1.0f) : 1.0f;\n"
"    if (mw <= 0.001f) return;\n"
"    float4 px = img[idx], bl = blur[idx];\n"
"    float r = px.x, g = px.y, b = px.z, luma = 0.2126f * r + 0.7152f * g + 0.0722f * b;\n"
"    float bl_l = 0.2126f * bl.x + 0.7152f * bl.y + 0.0722f * bl.z;\n"
"    if (mode == 1) {\n"
"        float diff = luma - bl_l, sw = native_exp(-(diff * diff) * p3);\n"
"        float dl = luma + (bl_l - luma) * (p1 * sw), sc = (luma > 1e-6f) ? (dl / luma) : 1.0f;\n"
"        float cw = 1.0f - p2 * (0.4f + 0.6f * sw);\n"
"        float cr = bl.x + (r * sc - bl.x) * cw, cg = bl.y + (g * sc - bl.y) * cw, cb = bl.z + (b * sc - bl.z) * cw;\n"
"        img[idx] = (float4)(r * (1.0f - mw) + cr * mw, g * (1.0f - mw) + cg * mw, b * (1.0f - mw) + cb * mw, px.w);\n"
"    } else if (mode == 2) {\n"
"        if (p1 < 0.0f) {\n"
"            float diff_p = fabs(sqrt(fmax(r, 0.0f)) - sqrt(fmax(bl.x, 0.0f))) + fabs(sqrt(fmax(g, 0.0f)) - sqrt(fmax(bl.y, 0.0f))) + fabs(sqrt(fmax(b, 0.0f)) - sqrt(fmax(bl.z, 0.0f))); float edge_keep = 1.0f / (1.0f + (diff_p * diff_p) * 18.0f); float bld = 0.82f * (1.0f - native_exp(p1 * 0.85f)) * edge_keep * mw;\n"
"            img[idx] = (float4)(r + (bl.x - r) * bld, g + (bl.y - g) * bld, b + (bl.z - b) * bld, px.w);\n"
"        } else if (luma > 0.004f) {\n"
"            float pl = sqrt(luma), pbl = sqrt(fmax(bl_l, 0.0f)); float pdiff = pl - pbl, es = 1.0f / (1.0f + (pdiff * pdiff) * 14.0f);\n"
"            float hg = clampf_sp(1.0f - fmax(luma, bl_l) * 1.10f, 0.0f, 1.0f);\n"
"            float tg = 4.0f * pl * (1.0f - pl), sd = tanh(pdiff * 2.6f) * 0.14f * es * hg;\n"
"            float npl = clampf_sp(pl + sd * (p1 * 1.15f) * (0.35f + 0.65f * tg) * mw, 0.0f, 1.0f);\n"
"            float tl = npl * npl;\n"
"            float gn = clampf_sp(tl / luma, 0.50f, 2.0f);\n"
"            img[idx] = (float4)(clampf_sp(r * gn, 0.0f, 1.0f), clampf_sp(g * gn, 0.0f, 1.0f), clampf_sp(b * gn, 0.0f, 1.0f), px.w);\n"
"        }\n"
"    } else if (mode == 3 && luma > 1e-6f) {\n"
"        int rad_b = clamp((int)round(p2 * 1.3f), 1, 3);\n"
"        float sum_l = luma * 2.5f, sum_w = 2.5f;\n"
"        for (int dy = -rad_b; dy <= rad_b; dy++) {\n"
"            int yy = clamp(y + dy, 0, h - 1);\n"
"            for (int dx = -rad_b; dx <= rad_b; dx++) {\n"
"                if (dx == 0 && dy == 0) continue;\n"
"                int xx = clamp(x + dx, 0, w - 1);\n"
"                float4 nb = blur[yy * w + xx];\n"
"                float nl = 0.2126f * nb.x + 0.7152f * nb.y + 0.0722f * nb.z;\n"
"                float dl = nl - luma;\n"
"                float wt = native_exp(-(float)(dx*dx + dy*dy) / (2.0f * fmax(0.4f, p2 * p2)) - (dl * dl) * 24.0f);\n"
"                sum_l += nl * wt; sum_w += wt;\n"
"            }\n"
"        }\n"
"        float bilat_l = sum_l / sum_w;\n"
"        float diff = luma - bilat_l, ad = fabs(diff), thr = fmax(0.0015f, p3 * 0.5f);\n"
"        float res_comp = (w <= 3600) ? 0.68f : 1.0f;\n"
        "        float sg = ((ad * ad) / (ad * ad + thr * thr)) * res_comp;\n"
"        float tl = clampf_sp(luma + diff * sg * p1 * 4.80f * mw, luma * 0.82f, fmin(1.0f, luma * 1.42f + 0.025f)), gn = tl / luma;\n"
"        img[idx] = (float4)(clampf_sp(r * gn, 0.0f, 1.0f), clampf_sp(g * gn, 0.0f, 1.0f), clampf_sp(b * gn, 0.0f, 1.0f), px.w);\n"
"    } else if (mode == 4) {\n"
"        float diff = luma - bl_l;\n"
"        float sig = 90.0f / (1.0f + p2 * 2.5f);\n"
"        float edge_w = native_exp(-(diff * diff) * sig);\n"
"        float sh_boost = clampf_sp(1.25f - luma * 3.5f, 0.25f, 1.0f);\n"
"        float str = fmax(p1 * 0.85f, p2 * 1.35f);\n"
"        float cw = clampf_sp(str * edge_w * sh_boost * mw, 0.0f, 0.98f);\n"
"        float r_sc = (bl_l > 1e-5f) ? (luma / bl_l) : 1.0f;\n"
"        float cr = r + (bl.x * r_sc - r) * cw;\n"
"        float cg = g + (bl.y * r_sc - g) * cw;\n"
"        float cb = b + (bl.z * r_sc - b) * cw;\n"
"        float deep_sh = clampf_sp(1.0f - luma / (0.012f + p2 * 0.045f), 0.0f, 1.0f) * p2 * 0.85f * mw;\n"
"        cr = cr + (luma - cr) * deep_sh;\n"
"        cg = cg + (luma - cg) * deep_sh;\n"
"        cb = cb + (luma - cb) * deep_sh;\n"
"        img[idx] = (float4)(cr, cg, cb, px.w);\n"
"    }\n"
"}\n";

static bool ensure_spatial_cl(size_t ib, size_t mb) {
    if (!pl_cl_is_available() || !ensure_vram(ib, mb)) return false;
    cl_int err = 0;
    if (!g_prog_sp) {
        cl_device_id dev = NULL; clGetCommandQueueInfo(g_queue, CL_QUEUE_DEVICE, sizeof(dev), &dev, NULL);
        g_prog_sp = clCreateProgramWithSource(g_ctx, 1, &CL_SPATIAL_SRC, NULL, &err);
        if (!g_prog_sp || clBuildProgram(g_prog_sp, 1, &dev, NULL, NULL, NULL) != CL_SUCCESS) { if (g_prog_sp) { clReleaseProgram(g_prog_sp); g_prog_sp = NULL; } return false; }
        g_k_bh = clCreateKernel(g_prog_sp, "pl_blur_h", &err);
        g_k_bv = clCreateKernel(g_prog_sp, "pl_blur_v", &err);
        g_k_sp = clCreateKernel(g_prog_sp, "pl_spatial_kernel", &err);
        if (!g_k_bh || !g_k_bv || !g_k_sp) return false;
    }
    if (!g_vram_tmp || g_vram_sp_bytes < ib) {
        if (g_queue) clFinish(g_queue);
        if (g_vram_tmp) clReleaseMemObject(g_vram_tmp);
        if (g_vram_blur) clReleaseMemObject(g_vram_blur);
        g_vram_tmp = clCreateBuffer(g_ctx, CL_MEM_READ_WRITE, ib, NULL, &err);
        g_vram_blur = clCreateBuffer(g_ctx, CL_MEM_READ_WRITE, ib, NULL, &err);
        if (!g_vram_tmp || !g_vram_blur) return false;
        g_vram_sp_bytes = ib;
    }
    return true;
}

bool pl_cl_run_spatial_filter(float *rgba, const float *mask_map, int w, int h, int mode, int rad, float p1, float p2, float p3) {
    if (!rgba || w <= 0 || h <= 0 || rad < 1) return false;
    size_t ib = (size_t)w * h * 4 * sizeof(float), mb = (size_t)w * h * sizeof(float);
    bool res = (g_frame_resident && w == g_res_w && h == g_res_h);
    if (!res) {
        pthread_mutex_lock(&g_cl_mtx);
        if (!ensure_spatial_cl(ib, mb)) { pthread_mutex_unlock(&g_cl_mtx); return false; }
        if (clEnqueueWriteBuffer(g_queue, g_vram_img, CL_TRUE, 0, ib, rgba, 0, NULL, NULL) != CL_SUCCESS) { pthread_mutex_unlock(&g_cl_mtx); return false; }
    } else if (!ensure_spatial_cl(ib, mb)) { return false; }
    int hm = (mask_map != NULL) ? 1 : 0;
    if (hm && clEnqueueWriteBuffer(g_queue, g_vram_mask, CL_TRUE, 0, mb, mask_map, 0, NULL, NULL) != CL_SUCCESS) { if (!res) pthread_mutex_unlock(&g_cl_mtx); return false; }
    if (mode == 3) { clEnqueueCopyBuffer(g_queue, g_vram_img, g_vram_blur, 0, 0, ib, 0, NULL, NULL); } else {
    clSetKernelArg(g_k_bh, 0, sizeof(cl_mem), &g_vram_img); clSetKernelArg(g_k_bh, 1, sizeof(cl_mem), &g_vram_tmp);
    clSetKernelArg(g_k_bh, 2, sizeof(int), &w); clSetKernelArg(g_k_bh, 3, sizeof(int), &h); clSetKernelArg(g_k_bh, 4, sizeof(int), &rad);
    size_t gh = (size_t)h; if (clEnqueueNDRangeKernel(g_queue, g_k_bh, 1, NULL, &gh, NULL, 0, NULL, NULL) != CL_SUCCESS) { if (!res) pthread_mutex_unlock(&g_cl_mtx); return false; }
    clSetKernelArg(g_k_bv, 0, sizeof(cl_mem), &g_vram_tmp); clSetKernelArg(g_k_bv, 1, sizeof(cl_mem), &g_vram_blur);
    clSetKernelArg(g_k_bv, 2, sizeof(int), &w); clSetKernelArg(g_k_bv, 3, sizeof(int), &h); clSetKernelArg(g_k_bv, 4, sizeof(int), &rad);
    size_t gw = (size_t)w; if (clEnqueueNDRangeKernel(g_queue, g_k_bv, 1, NULL, &gw, NULL, 0, NULL, NULL) != CL_SUCCESS) { if (!res) pthread_mutex_unlock(&g_cl_mtx); return false; }
    if (mode == 2) {
        int r2 = (rad / 2 > 1) ? (rad / 2) : 1;
        clSetKernelArg(g_k_bh, 0, sizeof(cl_mem), &g_vram_blur); clSetKernelArg(g_k_bh, 1, sizeof(cl_mem), &g_vram_tmp); clSetKernelArg(g_k_bh, 4, sizeof(int), &r2);
        clEnqueueNDRangeKernel(g_queue, g_k_bh, 1, NULL, &gh, NULL, 0, NULL, NULL);
        clSetKernelArg(g_k_bv, 0, sizeof(cl_mem), &g_vram_tmp); clSetKernelArg(g_k_bv, 1, sizeof(cl_mem), &g_vram_blur); clSetKernelArg(g_k_bv, 4, sizeof(int), &r2);
        clEnqueueNDRangeKernel(g_queue, g_k_bv, 1, NULL, &gw, NULL, 0, NULL, NULL);
    }
    }
    int a = 0;
    clSetKernelArg(g_k_sp, a++, sizeof(cl_mem), &g_vram_img); clSetKernelArg(g_k_sp, a++, sizeof(cl_mem), &g_vram_blur); clSetKernelArg(g_k_sp, a++, sizeof(cl_mem), &g_vram_mask);
    clSetKernelArg(g_k_sp, a++, sizeof(int), &hm); clSetKernelArg(g_k_sp, a++, sizeof(int), &w); clSetKernelArg(g_k_sp, a++, sizeof(int), &h);
    clSetKernelArg(g_k_sp, a++, sizeof(int), &mode); clSetKernelArg(g_k_sp, a++, sizeof(float), &p1); clSetKernelArg(g_k_sp, a++, sizeof(float), &p2); clSetKernelArg(g_k_sp, a++, sizeof(float), &p3);
    size_t gs[2] = { (size_t)w, (size_t)h };
    bool ok = (clEnqueueNDRangeKernel(g_queue, g_k_sp, 2, NULL, gs, NULL, 0, NULL, NULL) == CL_SUCCESS);
    if (ok && !res) ok = (clEnqueueReadBuffer(g_queue, g_vram_img, CL_TRUE, 0, ib, rgba, 0, NULL, NULL) == CL_SUCCESS);
    if (!res) pthread_mutex_unlock(&g_cl_mtx);
    return ok;
}

static cl_program g_prog_wv = NULL;
static cl_kernel g_k_wv_fwd = NULL, g_k_wv_h = NULL, g_k_wv_v = NULL, g_k_wv_inv = NULL, g_k_wv_post = NULL;
static cl_mem g_vram_wv_a = NULL, g_vram_wv_b = NULL, g_vram_wv_acc = NULL;
static size_t g_vram_wv_bytes = 0;

static const char *CL_WAVELET_SRC =
"inline float anscombe_fwd(float x) { float v = fmax(0.0f, x) * 4096.0f; return (2.0f * sqrt(v + 0.375f)) / 128.005859f; }\n"
"inline float anscombe_inv(float u) { float y = fmax(0.0f, u) * 128.005859f; return fmax(0.0f, (y * 0.5f) * (y * 0.5f) - 0.375f) / 4096.0f; }\n"
"__kernel void pl_wv_fwd(__global const float4 *img, __global float4 *cur, __global float4 *acc, int n) {\n"
"    int i = get_global_id(0); if (i >= n) return;\n"
"    float4 px = img[i]; float ar = anscombe_fwd(px.x), ag = anscombe_fwd(px.y), ab = anscombe_fwd(px.z);\n"
"    float y = 0.2126f * ar + 0.7152f * ag + 0.0722f * ab;\n"
"    cur[i] = (float4)(y, (ab - y) / 1.8556f, (ar - y) / 1.5748f, y); acc[i] = (float4)(0.0f);\n"
"}\n"
"__kernel void pl_wv_h(__global const float4 *in_b, __global float4 *tmp_b, int w, int h, int st) {\n"
"    int x = get_global_id(0), y = get_global_id(1); if (x >= w || y >= h) return;\n"
"    int xm2 = clamp((int)abs(x - 2*st), 0, w-1), xm1 = clamp((int)abs(x - st), 0, w-1);\n"
"    int xp1 = x + st; if (xp1 >= w) xp1 = clamp(2*w - 2 - xp1, 0, w-1);\n"
"    int xp2 = x + 2*st; if (xp2 >= w) xp2 = clamp(2*w - 2 - xp2, 0, w-1);\n"
"    int r = y * w;\n"
"    tmp_b[r+x] = (in_b[r+xm2] + 4.0f*in_b[r+xm1] + 6.0f*in_b[r+x] + 4.0f*in_b[r+xp1] + in_b[r+xp2]) * 0.0625f;\n"
"}\n"
"__kernel void pl_wv_v_step(__global const float4 *cur_b, __global const float4 *tmp_b, __global float4 *nxt_b, __global float4 *acc_b, int w, int h, int st, int lvl, float luma, float chroma, float blotches) {\n"
"    int x = get_global_id(0), y = get_global_id(1); if (x >= w || y >= h) return;\n"
"    int ym2 = clamp((int)abs(y - 2*st), 0, h-1), ym1 = clamp((int)abs(y - st), 0, h-1);\n"
"    int yp1 = y + st; if (yp1 >= h) yp1 = clamp(2*h - 2 - yp1, 0, h-1);\n"
"    int yp2 = y + 2*st; if (yp2 >= h) yp2 = clamp(2*h - 2 - yp2, 0, h-1);\n"
"    int i = y * w + x;\n"
"    float4 sm = (tmp_b[ym2*w+x] + 4.0f*tmp_b[ym1*w+x] + 6.0f*tmp_b[i] + 4.0f*tmp_b[yp1*w+x] + tmp_b[yp2*w+x]) * 0.0625f;\n"
"    float4 c = cur_b[i], d = c - sm;\n"
"    float l_eff = native_powr(clamp(luma, 0.0f, 1.0f), 1.25f) * 0.68f;\n"
"    float ls = (lvl==0)?1.0f:((lvl==1)?0.68f:((lvl==2)?0.46f:0.31f)), thy = l_eff * 0.042f * ls, ay = fabs(d.x);\n"
"    float dy = (lvl >= 4) ? d.x : ((ay <= thy) ? 0.0f : copysign(ay - thy, d.x));\n"
"    if (luma > 0.005f && luma <= 0.35f && lvl <= 1 && ay > thy * 2.4f) dy *= (lvl == 0) ? (1.0f + luma * 0.25f) : (1.0f + luma * 0.15f);\n"
"    float cs = (lvl==0)?1.0f:((lvl==1)?0.88f:((lvl==2)?0.78f:((lvl==3)?0.70f:0.65f))), shw = clamp(1.35f - c.w * 1.6f, 0.35f, 1.0f);\n"
"    float c_eff = native_powr(clamp(chroma, 0.0f, 1.0f), 1.15f) * 0.85f;\n"
"    float b_eff = native_powr(clamp(blotches, 0.0f, 1.0f), 1.10f) * 0.95f;\n"
"    float sh_only = clamp(0.65f - c.w * 2.8f, 0.0f, 1.0f);\n"
"    float thc = ((lvl <= 1) ? (c_eff * 0.014f * cs) : 0.0f) + ((lvl >= 3) ? (b_eff * 0.035f * shw * sh_only) : 0.0f);\n"
"    float dcb = (fabs(d.y) <= thc) ? 0.0f : copysign(fabs(d.y) - thc, d.y);\n"
"    float dcr = (fabs(d.z) <= thc) ? 0.0f : copysign(fabs(d.z) - thc, d.z);\n"
"    acc_b[i] += (float4)(dy, dcb, dcr, 0.0f); nxt_b[i] = sm;\n"
"}\n"
"__kernel void pl_wv_inv(__global float4 *img, __global const float4 *res_b, __global const float4 *acc_b, __global const float *mask, int hm, int n, float blotches) {\n"
"    int i = get_global_id(0); if (i >= n) return;\n"
"    float mw = hm ? mask[i] : 1.0f; if (mw <= 0.001f) return;\n"
"    float4 px = img[i], rs = res_b[i], rec = rs + acc_b[i];\n"
"    (void)blotches;\n"
"    float ar = fmax(0.0f, rec.x + 1.5748f*rec.z), ab = fmax(0.0f, rec.x + 1.8556f*rec.y), ag = fmax(0.0f, (rec.x - 0.2126f*ar - 0.0722f*ab) / 0.7152f);\n"
"    float nr = anscombe_inv(ar), ng = anscombe_inv(ag), nb = anscombe_inv(ab);\n"
"    img[i] = (float4)(px.x + (nr - px.x)*mw, px.y + (ng - px.y)*mw, px.z + (nb - px.z)*mw, px.w);\n"
"}\n"
"__kernel void pl_wv_post(__global const float4 *in_img, __global float4 *out_img, __global const float *mask, int hm, int w, int h, float luma, float chroma, float blotches) {\n"
"    int x = get_global_id(0), y = get_global_id(1); if (x >= w || y >= h) return;\n"
"    int idx = y * w + x; float4 orig = in_img[idx];\n"
"    float mw = hm ? mask[idx] : 1.0f; if (mw <= 0.001f || chroma <= 0.35f) { out_img[idx] = orig; return; }\n"
"    float yc = 0.2126f * orig.x + 0.7152f * orig.y + 0.0722f * orig.z;\n"
"    float vb[9], vr[9]; int k = 0;\n"
"    for (int dy = -1; dy <= 1; dy++) { int yy = clamp(y + dy, 0, h - 1); for (int dx = -1; dx <= 1; dx++) {\n"
"        int xx = clamp(x + dx, 0, w - 1); float4 p = in_img[yy * w + xx];\n"
"        float yv = 0.2126f * p.x + 0.7152f * p.y + 0.0722f * p.z;\n"
"        vb[k] = p.z - yv; vr[k] = p.x - yv; k++;\n"
"    } }\n"
"    for (int a = 0; a < 5; a++) { int mb = a, mr = a; for (int j = a + 1; j < 9; j++) { if (vb[j] < vb[mb]) mb = j; if (vr[j] < vr[mr]) mr = j; } float tb = vb[a]; vb[a] = vb[mb]; vb[mb] = tb; float tr = vr[a]; vr[a] = vr[mr]; vr[mr] = tr; }\n"
"    float blend = clamp((chroma - 0.35f) * 1.1f, 0.0f, 0.65f) * mw;\n"
"    float nr = fmax(0.0f, yc + vr[4]), nb = fmax(0.0f, yc + vb[4]);\n"
"    float ng = fmax(0.0f, (yc - 0.2126f * nr - 0.0722f * nb) / 0.7152f);\n"
"    out_img[idx] = (float4)(orig.x + (nr - orig.x) * blend, orig.y + (ng - orig.y) * blend, orig.z + (nb - orig.z) * blend, orig.w);\n"
"}\n";

static bool ensure_wavelet_cl(size_t ib, size_t mb) {
    if (!pl_cl_is_available()) return false;
    cl_int err;
    if (!g_prog_wv) {
        cl_device_id dev = NULL; clGetCommandQueueInfo(g_queue, CL_QUEUE_DEVICE, sizeof(dev), &dev, NULL);
        g_prog_wv = clCreateProgramWithSource(g_ctx, 1, &CL_WAVELET_SRC, NULL, &err);
        if (!g_prog_wv || clBuildProgram(g_prog_wv, 1, &dev, NULL, NULL, NULL) != CL_SUCCESS) { if (g_prog_wv) { clReleaseProgram(g_prog_wv); g_prog_wv = NULL; } return false; }
        g_k_wv_fwd = clCreateKernel(g_prog_wv, "pl_wv_fwd", &err); g_k_wv_h = clCreateKernel(g_prog_wv, "pl_wv_h", &err);
        g_k_wv_v = clCreateKernel(g_prog_wv, "pl_wv_v_step", &err); g_k_wv_inv = clCreateKernel(g_prog_wv, "pl_wv_inv", &err); g_k_wv_post = clCreateKernel(g_prog_wv, "pl_wv_post", &err);
        if (!g_k_wv_fwd || !g_k_wv_h || !g_k_wv_v || !g_k_wv_inv || !g_k_wv_post) return false;
    }
    if (!g_vram_img || g_vram_img_bytes < ib) { if (g_vram_img) clReleaseMemObject(g_vram_img); g_vram_img = clCreateBuffer(g_ctx, CL_MEM_READ_WRITE, ib, NULL, &err); g_vram_img_bytes = g_vram_img ? ib : 0; }
    if (!g_vram_mask || g_vram_mask_bytes < mb) { if (g_vram_mask) clReleaseMemObject(g_vram_mask); g_vram_mask = clCreateBuffer(g_ctx, CL_MEM_READ_ONLY, mb, NULL, &err); g_vram_mask_bytes = g_vram_mask ? mb : 0; }
    if (!g_vram_wv_a || g_vram_wv_bytes < ib) {
        if (g_vram_wv_a) clReleaseMemObject(g_vram_wv_a); if (g_vram_wv_b) clReleaseMemObject(g_vram_wv_b); if (g_vram_wv_acc) clReleaseMemObject(g_vram_wv_acc);
        g_vram_wv_a = clCreateBuffer(g_ctx, CL_MEM_READ_WRITE, ib, NULL, &err); g_vram_wv_b = clCreateBuffer(g_ctx, CL_MEM_READ_WRITE, ib, NULL, &err); g_vram_wv_acc = clCreateBuffer(g_ctx, CL_MEM_READ_WRITE, ib, NULL, &err);
        g_vram_wv_bytes = (g_vram_wv_a && g_vram_wv_b && g_vram_wv_acc) ? ib : 0;
    }
    return (g_vram_img && g_vram_mask && g_vram_wv_bytes >= ib);
}

bool pl_cl_run_wavelet_denoise(float *rgba, const float *mask_map, int w, int h, float luma, float chroma, float blotches) {
    if (!rgba || w <= 0 || h <= 0 || g_frame_resident) return false;
    int n = w * h, hm = (mask_map != NULL) ? 1 : 0, steps[6] = { 1, 2, 4, 8, 16, 32 };
    size_t ib = (size_t)n * 4 * sizeof(float), mb = (size_t)n * sizeof(float), gn = (size_t)n, gs[2] = { (size_t)w, (size_t)h };
    pthread_mutex_lock(&g_cl_mtx);
    if (!ensure_wavelet_cl(ib, mb)) { pthread_mutex_unlock(&g_cl_mtx); return false; }
    clEnqueueWriteBuffer(g_queue, g_vram_img, CL_TRUE, 0, ib, rgba, 0, NULL, NULL);
    if (hm) clEnqueueWriteBuffer(g_queue, g_vram_mask, CL_TRUE, 0, mb, mask_map, 0, NULL, NULL);
    clSetKernelArg(g_k_wv_fwd, 0, sizeof(cl_mem), &g_vram_img); clSetKernelArg(g_k_wv_fwd, 1, sizeof(cl_mem), &g_vram_wv_a);
    clSetKernelArg(g_k_wv_fwd, 2, sizeof(cl_mem), &g_vram_wv_acc); clSetKernelArg(g_k_wv_fwd, 3, sizeof(int), &n);
    clEnqueueNDRangeKernel(g_queue, g_k_wv_fwd, 1, NULL, &gn, NULL, 0, NULL, NULL);
    int max_st = (w < h ? w : h) / 2;
    for (int lvl = 0; lvl < 3; lvl++) {
        int st = steps[lvl];
        if (st > max_st && lvl >= 2) break;
        clSetKernelArg(g_k_wv_h, 0, sizeof(cl_mem), &g_vram_wv_a); clSetKernelArg(g_k_wv_h, 1, sizeof(cl_mem), &g_vram_wv_b);
        clSetKernelArg(g_k_wv_h, 2, sizeof(int), &w); clSetKernelArg(g_k_wv_h, 3, sizeof(int), &h); clSetKernelArg(g_k_wv_h, 4, sizeof(int), &st);
        clEnqueueNDRangeKernel(g_queue, g_k_wv_h, 2, NULL, gs, NULL, 0, NULL, NULL);
        int a = 0;
        clSetKernelArg(g_k_wv_v, a++, sizeof(cl_mem), &g_vram_wv_a); clSetKernelArg(g_k_wv_v, a++, sizeof(cl_mem), &g_vram_wv_b);
        clSetKernelArg(g_k_wv_v, a++, sizeof(cl_mem), &g_vram_wv_a); clSetKernelArg(g_k_wv_v, a++, sizeof(cl_mem), &g_vram_wv_acc);
        clSetKernelArg(g_k_wv_v, a++, sizeof(int), &w); clSetKernelArg(g_k_wv_v, a++, sizeof(int), &h); clSetKernelArg(g_k_wv_v, a++, sizeof(int), &st);
        clSetKernelArg(g_k_wv_v, a++, sizeof(int), &lvl); clSetKernelArg(g_k_wv_v, a++, sizeof(float), &luma); clSetKernelArg(g_k_wv_v, a++, sizeof(float), &chroma); clSetKernelArg(g_k_wv_v, a++, sizeof(float), &blotches);
        clEnqueueNDRangeKernel(g_queue, g_k_wv_v, 2, NULL, gs, NULL, 0, NULL, NULL);
    }
    int b = 0;
    clSetKernelArg(g_k_wv_inv, b++, sizeof(cl_mem), &g_vram_img); clSetKernelArg(g_k_wv_inv, b++, sizeof(cl_mem), &g_vram_wv_a);
    clSetKernelArg(g_k_wv_inv, b++, sizeof(cl_mem), &g_vram_wv_acc); clSetKernelArg(g_k_wv_inv, b++, sizeof(cl_mem), &g_vram_mask);
    clSetKernelArg(g_k_wv_inv, b++, sizeof(int), &hm); clSetKernelArg(g_k_wv_inv, b++, sizeof(int), &n); clSetKernelArg(g_k_wv_inv, b++, sizeof(float), &blotches);
    bool ok = (clEnqueueNDRangeKernel(g_queue, g_k_wv_inv, 1, NULL, &gn, NULL, 0, NULL, NULL) == CL_SUCCESS);
    if (ok) {
        int p_arg = 0;
        clSetKernelArg(g_k_wv_post, p_arg++, sizeof(cl_mem), &g_vram_img);
        clSetKernelArg(g_k_wv_post, p_arg++, sizeof(cl_mem), &g_vram_wv_a);
        clSetKernelArg(g_k_wv_post, p_arg++, sizeof(cl_mem), &g_vram_mask);
        clSetKernelArg(g_k_wv_post, p_arg++, sizeof(int), &hm);
        clSetKernelArg(g_k_wv_post, p_arg++, sizeof(int), &w);
        clSetKernelArg(g_k_wv_post, p_arg++, sizeof(int), &h);
        clSetKernelArg(g_k_wv_post, p_arg++, sizeof(float), &luma);
        clSetKernelArg(g_k_wv_post, p_arg++, sizeof(float), &chroma);
        clSetKernelArg(g_k_wv_post, p_arg++, sizeof(float), &blotches);
        ok = (clEnqueueNDRangeKernel(g_queue, g_k_wv_post, 2, NULL, gs, NULL, 0, NULL, NULL) == CL_SUCCESS);
    }
    if (ok) ok = (clEnqueueReadBuffer(g_queue, g_vram_wv_a, CL_TRUE, 0, ib, rgba, 0, NULL, NULL) == CL_SUCCESS);
    { if (g_queue) clFinish(g_queue); pthread_mutex_unlock(&g_cl_mtx); }
    return ok;
}


static cl_program g_prog_bgra = NULL;
static cl_kernel g_k_bgra = NULL;
static cl_mem g_vram_bgra = NULL;
static size_t g_vram_bgra_bytes = 0;

static const char *CL_BGRA_SRC =
"inline float lin2srgb_cl(float c) {\n"
"    c = clamp(c, 0.0f, 1.0f);\n"
"    return (c <= 0.0031308f) ? (12.92f * c) : (1.055f * native_powr(c, 1.0f / 2.4f) - 0.055f);\n"
"}\n"
"__kernel void pl_srgb_bgra_kernel(__global const float4 *img, __global uchar4 *out_bgra, int w, int h, float cx0, float cy0, float cw, float ch, int dw, int dh) {\n"
"    int x = get_global_id(0), y = get_global_id(1);\n"
"    if (x >= dw || y >= dh) return;\n"
"    float nx = cx0 + ((float)x + 0.5f) / (float)dw * cw;\n"
"    float ny = cy0 + ((float)y + 0.5f) / (float)dh * ch;\n"
"    float fx = clamp(nx * (float)(w - 1), 0.0f, (float)(w - 1));\n"
"    float fy = clamp(ny * (float)(h - 1), 0.0f, (float)(h - 1));\n"
"    int x0 = (int)fx, y0 = (int)fy;\n"
"    int x1 = min(x0 + 1, w - 1), y1 = min(y0 + 1, h - 1);\n"
"    float tx = fx - (float)x0, ty = fy - (float)y0;\n"
"    float4 p00 = img[y0 * w + x0], p10 = img[y0 * w + x1], p01 = img[y1 * w + x0], p11 = img[y1 * w + x1];\n"
"    float4 c = mix(mix(p00, p10, tx), mix(p01, p11, tx), ty);\n"
"    uint idx = (uint)(y * dw + x);\n"
"    uint h1 = idx * 1973u + 26699u; h1 = (h1 << 13) ^ h1;\n"
"    float d1 = (float)((h1 * (h1 * h1 * 15731u + 789221u) + 1376312589u) & 0x7fffffffu) / 2147483648.0f;\n"
"    float dth = (d1 - 0.5f) * 0.75f;\n"
"    uchar sb = (uchar)clamp(lin2srgb_cl(c.z) * 255.0f + 0.5f + dth, 0.0f, 255.0f);\n"
"    uchar sg = (uchar)clamp(lin2srgb_cl(c.y) * 255.0f + 0.5f + dth, 0.0f, 255.0f);\n"
"    uchar sr = (uchar)clamp(lin2srgb_cl(c.x) * 255.0f + 0.5f + dth, 0.0f, 255.0f);\n"
"    out_bgra[idx] = (uchar4)(sb, sg, sr, (uchar)255);\n"
"}\n";

bool pl_cl_render_to_bgra(int w, int h, float cx0, float cy0, float cw, float ch, uint8_t *out_bgra, int dw, int dh) {
    if (!g_frame_resident || w != g_res_w || h != g_res_h || !out_bgra || dw <= 0 || dh <= 0) return false;
    cl_int err = 0;
    if (!g_prog_bgra) {
        cl_device_id dev = NULL; clGetCommandQueueInfo(g_queue, CL_QUEUE_DEVICE, sizeof(dev), &dev, NULL);
        g_prog_bgra = clCreateProgramWithSource(g_ctx, 1, &CL_BGRA_SRC, NULL, &err);
        if (!g_prog_bgra || clBuildProgram(g_prog_bgra, 1, &dev, NULL, NULL, NULL) != CL_SUCCESS) { if (g_prog_bgra) { clReleaseProgram(g_prog_bgra); g_prog_bgra = NULL; } return false; }
        g_k_bgra = clCreateKernel(g_prog_bgra, "pl_srgb_bgra_kernel", &err);
        if (!g_k_bgra) return false;
    }
    size_t ob = (size_t)dw * (size_t)dh * 4;
    if (!g_vram_bgra || g_vram_bgra_bytes < ob) {
        if (g_queue) clFinish(g_queue);
        if (g_vram_bgra) clReleaseMemObject(g_vram_bgra);
        g_vram_bgra = clCreateBuffer(g_ctx, CL_MEM_WRITE_ONLY, ob, NULL, &err);
        if (!g_vram_bgra) return false;
        g_vram_bgra_bytes = ob;
    }
    int a = 0;
    clSetKernelArg(g_k_bgra, a++, sizeof(cl_mem), &g_vram_img);
    clSetKernelArg(g_k_bgra, a++, sizeof(cl_mem), &g_vram_bgra);
    clSetKernelArg(g_k_bgra, a++, sizeof(int), &w); clSetKernelArg(g_k_bgra, a++, sizeof(int), &h);
    clSetKernelArg(g_k_bgra, a++, sizeof(float), &cx0); clSetKernelArg(g_k_bgra, a++, sizeof(float), &cy0);
    clSetKernelArg(g_k_bgra, a++, sizeof(float), &cw); clSetKernelArg(g_k_bgra, a++, sizeof(float), &ch);
    clSetKernelArg(g_k_bgra, a++, sizeof(int), &dw); clSetKernelArg(g_k_bgra, a++, sizeof(int), &dh);
    size_t gs[2] = { (size_t)dw, (size_t)dh };
    if (clEnqueueNDRangeKernel(g_queue, g_k_bgra, 2, NULL, gs, NULL, 0, NULL, NULL) != CL_SUCCESS) return false;
    bool ok = (clEnqueueReadBuffer(g_queue, g_vram_bgra, CL_TRUE, 0, ob, out_bgra, 0, NULL, NULL) == CL_SUCCESS);
    if (ok) {
        g_frame_resident = false; g_res_w = 0; g_res_h = 0;
        { if (g_queue) clFinish(g_queue); pthread_mutex_unlock(&g_cl_mtx); }
    }
    return ok;
}

__attribute__((destructor))
static void pl_cl_cleanup_all(void) {
    pl_cl_release_buffers();
    if (g_vram_bgra) { clReleaseMemObject(g_vram_bgra); g_vram_bgra = NULL; }
    if (g_k_bgra) clReleaseKernel(g_k_bgra);
    if (g_prog_bgra) clReleaseProgram(g_prog_bgra);
    if (g_vram_tmp) { clReleaseMemObject(g_vram_tmp); g_vram_tmp = NULL; }
    if (g_vram_blur) { clReleaseMemObject(g_vram_blur); g_vram_blur = NULL; }
    if (g_vram_wv_a) { clReleaseMemObject(g_vram_wv_a); g_vram_wv_a = NULL; }
    if (g_vram_wv_b) { clReleaseMemObject(g_vram_wv_b); g_vram_wv_b = NULL; }
    if (g_vram_wv_acc) { clReleaseMemObject(g_vram_wv_acc); g_vram_wv_acc = NULL; }
    if (g_k_wv_fwd) clReleaseKernel(g_k_wv_fwd);
    if (g_k_wv_h) clReleaseKernel(g_k_wv_h);
    if (g_k_wv_v) clReleaseKernel(g_k_wv_v);
    if (g_k_wv_inv) clReleaseKernel(g_k_wv_inv);
    if (g_k_wv_post) clReleaseKernel(g_k_wv_post);
    if (g_prog_wv) clReleaseProgram(g_prog_wv);
    if (g_k_bh) clReleaseKernel(g_k_bh);
    if (g_k_bv) clReleaseKernel(g_k_bv);
    if (g_k_sp) clReleaseKernel(g_k_sp);
    if (g_prog_sp) clReleaseProgram(g_prog_sp);
    if (g_kern_tone) clReleaseKernel(g_kern_tone);
    if (g_prog) clReleaseProgram(g_prog);
    if (g_queue) clReleaseCommandQueue(g_queue);
    if (g_ctx) clReleaseContext(g_ctx);
}

static void pl_cl_prebuild_all(cl_device_id dev) {
    cl_int err = 0;
    if (!g_prog_sp) {
        g_prog_sp = clCreateProgramWithSource(g_ctx, 1, &CL_SPATIAL_SRC, NULL, &err);
        if (g_prog_sp && clBuildProgram(g_prog_sp, 1, &dev, NULL, NULL, NULL) == CL_SUCCESS) {
            g_k_bh = clCreateKernel(g_prog_sp, "pl_blur_h", &err);
            g_k_bv = clCreateKernel(g_prog_sp, "pl_blur_v", &err);
            g_k_sp = clCreateKernel(g_prog_sp, "pl_spatial_kernel", &err);
        }
    }
    if (!g_prog_wv) {
        g_prog_wv = clCreateProgramWithSource(g_ctx, 1, &CL_WAVELET_SRC, NULL, &err);
        if (g_prog_wv && clBuildProgram(g_prog_wv, 1, &dev, NULL, NULL, NULL) == CL_SUCCESS) {
            g_k_wv_fwd = clCreateKernel(g_prog_wv, "pl_wv_fwd", &err);
            g_k_wv_h = clCreateKernel(g_prog_wv, "pl_wv_h", &err);
            g_k_wv_v = clCreateKernel(g_prog_wv, "pl_wv_v_step", &err);
            g_k_wv_inv = clCreateKernel(g_prog_wv, "pl_wv_inv", &err);
            g_k_wv_post = clCreateKernel(g_prog_wv, "pl_wv_post", &err);
        }
    }
    if (!g_prog_bgra) {
        g_prog_bgra = clCreateProgramWithSource(g_ctx, 1, &CL_BGRA_SRC, NULL, &err);
        if (g_prog_bgra && clBuildProgram(g_prog_bgra, 1, &dev, NULL, NULL, NULL) == CL_SUCCESS)
            g_k_bgra = clCreateKernel(g_prog_bgra, "pl_srgb_bgra_kernel", &err);
    }
}
