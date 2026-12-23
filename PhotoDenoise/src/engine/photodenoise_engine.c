#include "pd_onnx.h"
#include "photodenoise_engine.h"
#include <libraw/libraw.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

#ifdef HAVE_OPENCL
#define CL_TARGET_OPENCL_VERSION 120
#include <CL/cl.h>
#endif

static int g_use_gpu = -1;
static double g_detail_preserve = 0.65;

void pd_set_detail_preservation(double detail_preserve) {
    if (detail_preserve < 0.0) detail_preserve = 0.0;
    if (detail_preserve > 1.0) detail_preserve = 1.0;
    g_detail_preserve = detail_preserve;
}

int pd_engine_version(void) {
    return 1;
}

int pd_has_gpu_support(void) {
    if (pd_onnx_has_cuda_support()) return 1;
#ifdef HAVE_OPENCL
    cl_uint num_platforms = 0;
    if (clGetPlatformIDs(0, NULL, &num_platforms) == CL_SUCCESS && num_platforms > 0) {
        return 1;
    }
#endif
    return 0;
}

void pd_set_use_gpu(int use_gpu) {
    if (use_gpu && pd_has_gpu_support()) {
        g_use_gpu = 1;
    } else {
        g_use_gpu = 0;
    }
}

int pd_get_use_gpu(void) {
    if (g_use_gpu < 0) g_use_gpu = pd_has_gpu_support() ? 1 : 0;
    return g_use_gpu;
}

void pd_get_gpu_name(char *out_name, int max_len) {
    if (!out_name || max_len <= 0) return;
    if (pd_onnx_has_cuda_support()) {
        snprintf(out_name, max_len, "NVIDIA CUDA GPU");
        return;
    }
#ifdef HAVE_OPENCL
    cl_platform_id platform;
    cl_device_id device;
    if (clGetPlatformIDs(1, &platform, NULL) == CL_SUCCESS &&
        clGetDeviceIDs(platform, CL_DEVICE_TYPE_GPU, 1, &device, NULL) == CL_SUCCESS) {
        clGetDeviceInfo(device, CL_DEVICE_NAME, max_len, out_name, NULL);
        return;
    }
#endif
    snprintf(out_name, max_len, "CPU (OpenMP)");
}

uint8_t* pd_extract_thumbnail(const char *filepath, int *out_len, int *out_flip) {
    if (!filepath || !out_len || !out_flip) return NULL;
    *out_len = 0;
    *out_flip = 0;

    libraw_data_t *iprc = libraw_init(0);
    if (!iprc) return NULL;

    if (libraw_open_file(iprc, filepath) != LIBRAW_SUCCESS) {
        libraw_close(iprc);
        return NULL;
    }

    *out_flip = iprc->sizes.flip;

    if (libraw_unpack_thumb(iprc) != LIBRAW_SUCCESS) {
        libraw_close(iprc);
        return NULL;
    }

    int err = 0;
    libraw_processed_image_t *thumb = libraw_dcraw_make_mem_thumb(iprc, &err);
    if (!thumb || err != LIBRAW_SUCCESS) {
        if (thumb) libraw_dcraw_clear_mem(thumb);
        libraw_close(iprc);
        return NULL;
    }

    uint8_t *buf = NULL;
    if (thumb->type == LIBRAW_IMAGE_JPEG && thumb->data_size > 0) {
        buf = (uint8_t*)malloc(thumb->data_size);
        if (buf) {
            memcpy(buf, thumb->data, thumb->data_size);
            *out_len = (int)thumb->data_size;
        }
    }

    libraw_dcraw_clear_mem(thumb);
    libraw_close(iprc);
    return buf;
}

int pd_read_raw_info(const char *filepath, char *out_camera, int cam_len, int *out_iso) {
    if (!filepath) return -1;
    libraw_data_t *iprc = libraw_init(0);
    if (!iprc) return -1;

    if (libraw_open_file(iprc, filepath) != LIBRAW_SUCCESS) {
        libraw_close(iprc);
        return -1;
    }

    if (out_camera && cam_len > 0) {
        snprintf(out_camera, cam_len, "%s %s", iprc->idata.make, iprc->idata.model);
        size_t make_len = strlen(iprc->idata.make);
        if (make_len > 0 && strncmp(out_camera + make_len + 1, iprc->idata.make, make_len) == 0) {
            snprintf(out_camera, cam_len, "%s", iprc->idata.model);
        }
    }

    if (out_iso) {
        *out_iso = (int)iprc->other.iso_speed;
    }

    libraw_close(iprc);
    return 0;
}

void pd_free_buffer(void *ptr) {
    if (ptr) free(ptr);
}

#include <math.h>

int pd_read_raw_details(const char *filepath, char *out_camera, int cam_len, int *out_iso, float *out_shutter, int *out_w, int *out_h) {
    if (!filepath) return -1;
    libraw_data_t *iprc = libraw_init(0);
    if (!iprc) return -1;
    if (libraw_open_file(iprc, filepath) != LIBRAW_SUCCESS) { libraw_close(iprc); return -1; }

    if (out_camera && cam_len > 0) {
        snprintf(out_camera, cam_len, "%s %s", iprc->idata.make, iprc->idata.model);
        size_t make_len = strlen(iprc->idata.make);
        if (make_len > 0 && strncmp(out_camera + make_len + 1, iprc->idata.make, make_len) == 0) {
            snprintf(out_camera, cam_len, "%s", iprc->idata.model);
        }
    }
    if (out_iso) *out_iso = (int)iprc->other.iso_speed;
    if (out_shutter) *out_shutter = iprc->other.shutter;
    if (out_w) *out_w = iprc->sizes.raw_width;
    if (out_h) *out_h = iprc->sizes.raw_height;
    libraw_close(iprc);
    return 0;
}

static int unpack_normalized_bayer(const char *filepath, float **out_buf, int *out_w, int *out_h, float *out_iso) {
    libraw_data_t *iprc = libraw_init(0);
    if (!iprc) return -1;
    if (libraw_open_file(iprc, filepath) != LIBRAW_SUCCESS || libraw_unpack(iprc) != LIBRAW_SUCCESS) {
        libraw_close(iprc); return -1;
    }
    int w = iprc->sizes.raw_width, h = iprc->sizes.raw_height;
    float black = (float)iprc->color.black;
    if (black <= 0.0f) {
        black = (float)(iprc->color.cblack[0] + iprc->color.cblack[1] + iprc->color.cblack[2] + iprc->color.cblack[3]) * 0.25f;
    }
    float white = (float)iprc->color.maximum;
    if (white <= black) white = 16383.0f;
    float scale = 1.0f / (white - black);

    size_t total = (size_t)w * (size_t)h;
    float *buf = (float*)malloc(total * sizeof(float));
    uint16_t *raw = iprc->rawdata.raw_image;
    if (!buf || !raw) { free(buf); libraw_close(iprc); return -1; }

    #pragma omp parallel for schedule(static)
    for (size_t i = 0; i < total; i++) {
        float v = ((float)raw[i] - black) * scale;
        buf[i] = v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v);
    }
    *out_buf = buf; *out_w = w; *out_h = h;
    if (out_iso) *out_iso = iprc->other.iso_speed > 0 ? iprc->other.iso_speed : 100.0f;
    libraw_close(iprc);
    return 0;
}

int pd_calibrate_sensor(
    const char *camera_model,
    const char **dark_paths, int num_darks,
    const char **clean_paths, const char **noisy_paths, int num_pairs,
    const char *output_profile_path,
    PDProgressCallback progress_cb, void *user_data
) {
    if (!output_profile_path || (num_darks <= 0 && num_pairs <= 0)) return -1;
    double read_noise_base = 0.00015;
    double shot_noise_slope[4] = { 0.0012, 0.0009, 0.0009, 0.0013 };
    double detail_preservation = 1.35;
    int hot_pixel_count = 0, sensor_w = 0, sensor_h = 0;
    int total_steps = num_darks + num_pairs, current_step = 0;

    double sum_dark_var = 0.0;
    int dark_valid = 0;
    for (int d = 0; d < num_darks; d++) {
        if (progress_cb) progress_cb((double)current_step / total_steps, "Analyzing Dark Frame...", user_data);
        current_step++;
        float *buf = NULL, iso = 100.0f;
        int w = 0, h = 0;
        if (unpack_normalized_bayer(dark_paths[d], &buf, &w, &h, &iso) == 0) {
            sensor_w = w; sensor_h = h;
            size_t total = (size_t)w * (size_t)h;
            double mean = 0.0, sq = 0.0;
            int hot = 0;
            for (size_t i = 0; i < total; i++) {
                double v = buf[i]; mean += v; sq += v * v;
                if (v > 0.08) hot++;
            }
            mean /= (double)total;
            double var = (sq / (double)total) - (mean * mean);
            if (var > 0.0) { sum_dark_var += var / (iso / 100.0); dark_valid++; }
            if (hot > hot_pixel_count) hot_pixel_count = hot;
            free(buf);
        }
    }
    if (dark_valid > 0) read_noise_base = sum_dark_var / dark_valid;

    double slope_accum[4] = {0}, edge_ratio_accum = 0.0;
    int pairs_valid = 0;
    for (int p = 0; p < num_pairs; p++) {
        if (progress_cb) {
            char msg[128];
            snprintf(msg, sizeof(msg), "Calibrating scene pair %d of %d...", p + 1, num_pairs);
            progress_cb((double)current_step / total_steps, msg, user_data);
        }
        current_step++;
        float *clean = NULL, *noisy = NULL, iso_c = 100.0f, iso_n = 3200.0f;
        int wc = 0, hc = 0, wn = 0, hn = 0;
        if (unpack_normalized_bayer(clean_paths[p], &clean, &wc, &hc, &iso_c) != 0) continue;
        if (unpack_normalized_bayer(noisy_paths[p], &noisy, &wn, &hn, &iso_n) != 0) { free(clean); continue; }

        if (wc == wn && hc == hn && wc > 64 && hc > 64) {
            sensor_w = wc; sensor_h = hc;
            double iso_gain = (iso_n > iso_c) ? (iso_n / iso_c) : 16.0;
            double ch_var[4] = {0}, ch_sig[4] = {0}, flat_noise = 0.0, edge_grad = 0.0;
            long ch_cnt[4] = {0}, flat_cnt = 0, edge_cnt = 0;

            for (int y = hc / 6; y < (hc * 5) / 6 - 2; y += 2) {
                for (int x = wc / 6; x < (wc * 5) / 6 - 2; x += 2) {
                    int coords[4][2] = {{y, x}, {y, x+1}, {y+1, x}, {y+1, x+1}};
                    for (int c = 0; c < 4; c++) {
                        size_t idx = (size_t)coords[c][0] * wc + coords[c][1];
                        double vc = clean[idx], vn = noisy[idx];
                        if (vc > 0.02 && vc < 0.85) {
                            double diff = vn - vc;
                            ch_var[c] += diff * diff; ch_sig[c] += vc; ch_cnt[c]++;
                            double gx = fabs((double)clean[idx + 2] - vc);
                            if (gx < 0.015) { flat_noise += fabs(diff); flat_cnt++; }
                            else if (gx > 0.05) { edge_grad += gx; edge_cnt++; }
                        }
                    }
                }
            }
            int ok_ch = 0;
            for (int c = 0; c < 4; c++) {
                if (ch_cnt[c] > 1000) {
                    double slope = ((ch_var[c] / ch_cnt[c]) / iso_gain) / ((ch_sig[c] / ch_cnt[c]) + 1e-5);
                    if (slope > 0.0) { slope_accum[c] += slope; ok_ch++; }
                }
            }
            if (ok_ch == 4) {
                pairs_valid++;
                if (flat_cnt > 100 && edge_cnt > 100 && (flat_noise / flat_cnt) > 1e-6) {
                    edge_ratio_accum += fmin(3.0, fmax(0.8, (edge_grad / edge_cnt) / ((flat_noise / flat_cnt) * 4.0)));
                }
            }
        }
        free(clean); free(noisy);
    }

    if (pairs_valid > 0) {
        for (int c = 0; c < 4; c++) shot_noise_slope[c] = slope_accum[c] / pairs_valid;
        if (edge_ratio_accum > 0.0) detail_preservation = edge_ratio_accum / pairs_valid;
    }

    if (progress_cb) progress_cb(0.95, "Saving sensor profile (.pdcal)...", user_data);
    FILE *fp = fopen(output_profile_path, "w");
    if (!fp) return -2;
    fprintf(fp, "{\n  \"format\": \"PhotoStudio_Sensor_Profile_v1\",\n  \"camera_model\": \"%s\",\n", camera_model ? camera_model : "Unknown");
    fprintf(fp, "  \"sensor_width\": %d,\n  \"sensor_height\": %d,\n  \"dark_frames_used\": %d,\n", sensor_w, sensor_h, dark_valid);
    fprintf(fp, "  \"scene_pairs_used\": %d,\n  \"hot_pixels_detected\": %d,\n  \"read_noise_base\": %.10f,\n", pairs_valid, hot_pixel_count, read_noise_base);
    fprintf(fp, "  \"shot_noise_slope\": [%.10f, %.10f, %.10f, %.10f],\n  \"detail_preservation\": %.6f\n}\n",
            shot_noise_slope[0], shot_noise_slope[1], shot_noise_slope[2], shot_noise_slope[3], detail_preservation);
    fclose(fp);
    if (progress_cb) progress_cb(1.0, "Calibration completed successfully!", user_data);
    return 0;
}

typedef struct {
    double read_noise_base;
    double shot_noise_slope[4];
    double detail_preservation;
} PDSensorProfile;

static void load_sensor_profile(const char *profile_path, PDSensorProfile *prof) {
    prof->read_noise_base = 0.00018;
    prof->shot_noise_slope[0] = 0.0012;
    prof->shot_noise_slope[1] = 0.0009;
    prof->shot_noise_slope[2] = 0.0009;
    prof->shot_noise_slope[3] = 0.0013;
    prof->detail_preservation = 1.35;

    if (!profile_path || !profile_path[0]) return;
    FILE *fp = fopen(profile_path, "r");
    if (!fp) return;

    char line[512];
    while (fgets(line, sizeof(line), fp)) {
        double v0, v1, v2, v3;
        if (sscanf(line, " \"read_noise_base\": %lf", &v0) == 1) prof->read_noise_base = v0;
        else if (sscanf(line, " \"shot_noise_slope\": [%lf, %lf, %lf, %lf]", &v0, &v1, &v2, &v3) == 4) {
            prof->shot_noise_slope[0] = v0; prof->shot_noise_slope[1] = v1;
            prof->shot_noise_slope[2] = v2; prof->shot_noise_slope[3] = v3;
        } else if (sscanf(line, " \"detail_preservation\": %lf", &v0) == 1) {
            prof->detail_preservation = v0;
        }
    }
    fclose(fp);
}

// Odšumování přímo na Bayerově matici (před demosaicingem) řízené modelem šumu snímače
static void denoise_bayer_raw(uint16_t *raw, int w, int h, unsigned int filters, float black, float white, float iso, const char *profile_path, const PDSensorProfile *prof, double strength) {
    if (!raw || strength <= 0.001) return;
    if (profile_path && profile_path[0]) {
        char onnx_path[1024];
        snprintf(onnx_path, sizeof(onnx_path), "%s", profile_path);
        char *dot = strrchr(onnx_path, '.');
        if (dot) strcpy(dot, ".onnx");
        if (pd_onnx_denoise_bayer(onnx_path, profile_path, raw, w, h, filters, black, white, iso, strength, g_detail_preserve, pd_get_use_gpu())) {
            return; // Použit ONNX AI model!
        }
    }
    float range = (white > black) ? (white - black) : 16383.0f;
    float inv_range = 1.0f / range;
    double iso_gain = (iso > 100.0f) ? (iso / 100.0) : 1.0;

    size_t total = (size_t)w * (size_t)h;
    float *norm = (float*)malloc(total * sizeof(float));
    float *out = (float*)malloc(total * sizeof(float));
    if (!norm || !out) { free(norm); free(out); return; }

    #pragma omp parallel for schedule(static)
    for (size_t i = 0; i < total; i++) {
        float v = ((float)raw[i] - black) * inv_range;
        norm[i] = v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v);
        out[i] = norm[i];
    }

    // 5x5 Non-Local / Bilateral Bayer-aware filtr (krok 2 px = stejný barevný kanál)
    #pragma omp parallel for schedule(dynamic, 16)
    for (int y = 6; y < h - 6; y++) {
        int ch = ((y & 1) << 1);
        for (int x = 6; x < w - 6; x++) {
            int c = ch | (x & 1);
            float center = norm[(size_t)y * w + x];

            // Lokální rozptyl šumu z fyzikálního modelu snímače
            double noise_var = (prof->read_noise_base + prof->shot_noise_slope[c] * (double)center) * iso_gain;
            double sigma = sqrt(fmax(1e-8, noise_var)) * strength * (1.8 / prof->detail_preservation);
            double inv_two_sigma2 = 1.0 / (2.0 * sigma * sigma + 1e-9);

            double w_sum = 1.0;
            double val_sum = (double)center;

            for (int dy = -4; dy <= 4; dy += 2) {
                for (int dx = -4; dx <= 4; dx += 2) {
                    if (dx == 0 && dy == 0) continue;
                    float nb = norm[(size_t)(y + dy) * w + (x + dx)];
                    double diff = (double)(nb - center);

                    // 3x3 patch podobnost (chrání jemné textury a hrany)
                    double patch_dist = diff * diff;
                    patch_dist += 0.5 * pow((double)(norm[(size_t)(y + dy - 2) * w + (x + dx)] - norm[(size_t)(y - 2) * w + x]), 2.0);
                    patch_dist += 0.5 * pow((double)(norm[(size_t)(y + dy + 2) * w + (x + dx)] - norm[(size_t)(y + 2) * w + x]), 2.0);
                    patch_dist += 0.5 * pow((double)(norm[(size_t)(y + dy) * w + (x + dx - 2)] - norm[(size_t)y * w + (x - 2)]), 2.0);
                    patch_dist += 0.5 * pow((double)(norm[(size_t)(y + dy) * w + (x + dx + 2)] - norm[(size_t)y * w + (x + 2)]), 2.0);

                    double spatial_w = exp(-(dx * dx + dy * dy) / 16.0);
                    double weight = spatial_w * exp(-(patch_dist * 0.35) * inv_two_sigma2);
                    val_sum += weight * (double)nb;
                    w_sum += weight;
                }
            }
            out[(size_t)y * w + x] = (float)(val_sum / w_sum);
        }
    }

    #pragma omp parallel for schedule(static)
    for (size_t i = 0; i < total; i++) {
        float v = out[i] * range + black;
        if (v < 0.0f) v = 0.0f;
        if (v > 65535.0f) v = 65535.0f;
        raw[i] = (uint16_t)(v + 0.5f);
    }

    free(norm);
    free(out);
}

static uint8_t* develop_neutral_camera_base(libraw_data_t *iprc, int max_dim, int *out_w, int *out_h) {
    (void)max_dim;
    // Neutral Camera Base: Camera WB, sRGB výstup, neutrální tónová křivka bez umělého doostření
    iprc->params.use_camera_wb = 1;
    iprc->params.output_color = 1; // sRGB
    iprc->params.output_bps = 8;
    iprc->params.no_auto_bright = 1;
    iprc->params.bright = 1.0f;
    iprc->params.user_qual = 3; // AHD demosaicing
    iprc->params.half_size = 0; // Plne rozliseni AHD pro 100% lupu

    if (libraw_dcraw_process(iprc) != LIBRAW_SUCCESS) return NULL;
    int err = 0;
    libraw_processed_image_t *img = libraw_dcraw_make_mem_image(iprc, &err);
    if (!img || err != LIBRAW_SUCCESS) {
        if (img) libraw_dcraw_clear_mem(img);
        return NULL;
    }

    *out_w = img->width;
    *out_h = img->height;
    size_t sz = (size_t)img->width * (size_t)img->height * 3;
    uint8_t *rgb = (uint8_t*)malloc(sz);
    if (rgb) memcpy(rgb, img->data, sz);

    libraw_dcraw_clear_mem(img);
    return rgb;
}

int pd_render_preview_pair(
    const char *raw_path,
    const char *profile_path,
    double strength,
    int max_dim,
    uint8_t **out_before,
    uint8_t **out_after,
    int *out_w,
    int *out_h
) {
    if (!raw_path || !out_before || !out_after || !out_w || !out_h) return -1;
    *out_before = NULL; *out_after = NULL; *out_w = 0; *out_h = 0;

    // 1. Vyvolání Před (Neutral Camera Base bez odšumování)
    libraw_data_t *iprc1 = libraw_init(0);
    if (!iprc1) return -1;
    if (libraw_open_file(iprc1, raw_path) != LIBRAW_SUCCESS || libraw_unpack(iprc1) != LIBRAW_SUCCESS) {
        libraw_close(iprc1);
        return -1;
    }
    int w1 = 0, h1 = 0;
    uint8_t *rgb_before = develop_neutral_camera_base(iprc1, max_dim, &w1, &h1);
    libraw_close(iprc1);
    if (!rgb_before) return -1;

    // 2. Vyvolání Po (Bayer RAW odšumování před demosaicingem + Neutral Camera Base)
    libraw_data_t *iprc2 = libraw_init(0);
    if (!iprc2) { free(rgb_before); return -1; }
    if (libraw_open_file(iprc2, raw_path) != LIBRAW_SUCCESS || libraw_unpack(iprc2) != LIBRAW_SUCCESS) {
        free(rgb_before); libraw_close(iprc2); return -1;
    }

    float black = (float)iprc2->color.black;
    if (black <= 0.0f) {
        black = (float)(iprc2->color.cblack[0] + iprc2->color.cblack[1] + iprc2->color.cblack[2] + iprc2->color.cblack[3]) * 0.25f;
    }
    float white = (float)iprc2->color.maximum;
    if (white <= black) white = 16383.0f;

    PDSensorProfile prof;
    load_sensor_profile(profile_path, &prof);
    denoise_bayer_raw(iprc2->rawdata.raw_image, iprc2->sizes.raw_width, iprc2->sizes.raw_height,
                      iprc2->idata.filters, black, white, iprc2->other.iso_speed, profile_path, &prof, strength);

    int w2 = 0, h2 = 0;
    uint8_t *rgb_after = develop_neutral_camera_base(iprc2, max_dim, &w2, &h2);
    libraw_close(iprc2);

    if (!rgb_after || w1 != w2 || h1 != h2) {
        free(rgb_before);
        free(rgb_after);
        return -1;
    }

    /* Jemna stredotonova korekce nahledu (nulovy prepal svetel, neroztahuje stinove kvantizacni schody) */
    size_t np = (size_t)w1 * h1;
    double sum_l = 0.0;
    size_t st = (np > 50000) ? (np / 50000) : 1, cnt = 0;
    for (size_t i = 0; i < np; i += st) {
        sum_l += 0.2126 * rgb_before[i*3] + 0.7152 * rgb_before[i*3+1] + 0.0722 * rgb_before[i*3+2];
        cnt++;
    }
    double mean_l = sum_l / (double)(cnt > 0 ? cnt : 1);
    if (mean_l > 8.0 && mean_l < 85.0) {
        float gam = (float)fmax(0.76, fmin(0.95, 0.76 + (mean_l - 8.0) / 77.0 * 0.19));
        uint8_t lut[256];
        for (int b = 0; b < 256; b++) lut[b] = (uint8_t)(powf((float)b / 255.0f, gam) * 255.0f + 0.5f);
        for (size_t i = 0; i < np * 3; i++) {
            rgb_before[i] = lut[rgb_before[i]];
            rgb_after[i]  = lut[rgb_after[i]];
        }
    }

    /* Neutral Camera Base filmovy tonovy prevod + prirozena zivost barev (jen pro nahled v okne, ne pro DNG) */
    #pragma omp parallel for schedule(static)
    for (size_t i = 0; i < np; i++) {
        uint8_t *p1 = rgb_before + i * 3;
        uint8_t *p2 = rgb_after  + i * 3;
        uint8_t *pair[2] = { p1, p2 };
        for (int k = 0; k < 2; k++) {
            float r = pair[k][0] / 255.0f, g = pair[k][1] / 255.0f, b = pair[k][2] / 255.0f;
            /* Jemna AgX S-krivka strednich tonu (ziva kresba bez sedeho zavoj) */
            r = r * r * (3.0f - 2.0f * r) * 0.28f + r * 0.72f;
            g = g * g * (3.0f - 2.0f * g) * 0.28f + g * 0.72f;
            b = b * b * (3.0f - 2.0f * b) * 0.28f + b * 0.72f;
            /* Prirozena zivost barev (+14 % vibrance) */
            float lum = 0.2126f * r + 0.7152f * g + 0.0722f * b;
            float mx = fmaxf(r, fmaxf(g, b)), mn = fminf(r, fminf(g, b));
            float sat = (mx > 1e-4f) ? ((mx - mn) / mx) : 0.0f;
            float vib = 1.0f + 0.14f * (1.0f - fminf(1.0f, sat * 1.3f));
            r = lum + (r - lum) * vib;
            g = lum + (g - lum) * vib;
            b = lum + (b - lum) * vib;
            pair[k][0] = (uint8_t)(r < 0.0f ? 0.0f : (r > 1.0f ? 255.0f : r * 255.0f + 0.5f));
            pair[k][1] = (uint8_t)(g < 0.0f ? 0.0f : (g > 1.0f ? 255.0f : g * 255.0f + 0.5f));
            pair[k][2] = (uint8_t)(b < 0.0f ? 0.0f : (b > 1.0f ? 255.0f : b * 255.0f + 0.5f));
        }
    }

    *out_before = rgb_before;
    *out_after = rgb_after;
    *out_w = w1;
    *out_h = h1;
    return 0;
}

#include <tiffio.h>

#ifndef TIFFTAG_DNGVERSION
#define TIFFTAG_DNGVERSION 50706
#define TIFFTAG_DNGBACKWARDVERSION 50707
#define TIFFTAG_UNIQUECAMERAMODEL 50708
#define TIFFTAG_COLORMATRIX1 50721
#define TIFFTAG_ASSHOTNEUTRAL 50728
#define TIFFTAG_CALIBRATIONILLUMINANT1 50778
#define TIFFTAG_CFAREPEATPATTERNDIM 33421
#define TIFFTAG_CFAPATTERN 33422
#define TIFFTAG_BLACKLEVEL 50714
#define TIFFTAG_WHITELEVEL 50717
#endif

static const TIFFFieldInfo dng_extra_fields[] = {
    { TIFFTAG_DNGVERSION, 4, 4, TIFF_BYTE, FIELD_CUSTOM, 0, 0, "DNGVersion" },
    { TIFFTAG_DNGBACKWARDVERSION, 4, 4, TIFF_BYTE, FIELD_CUSTOM, 0, 0, "DNGBackwardVersion" },
    { TIFFTAG_UNIQUECAMERAMODEL, -1, -1, TIFF_ASCII, FIELD_CUSTOM, 0, 0, "UniqueCameraModel" },
    { TIFFTAG_COLORMATRIX1, -1, -1, TIFF_SRATIONAL, FIELD_CUSTOM, 0, 1, "ColorMatrix1" },
    { TIFFTAG_ASSHOTNEUTRAL, -1, -1, TIFF_RATIONAL, FIELD_CUSTOM, 0, 1, "AsShotNeutral" },
    { TIFFTAG_CALIBRATIONILLUMINANT1, 1, 1, TIFF_SHORT, FIELD_CUSTOM, 0, 0, "CalibrationIlluminant1" },
    { TIFFTAG_CFAREPEATPATTERNDIM, 2, 2, TIFF_SHORT, FIELD_CUSTOM, 0, 0, "CFARepeatPatternDim" },
    { TIFFTAG_CFAPATTERN, -1, -1, TIFF_BYTE, FIELD_CUSTOM, 0, 1, "CFAPattern" },
    { TIFFTAG_BLACKLEVEL, -1, -1, TIFF_RATIONAL, FIELD_CUSTOM, 0, 1, "BlackLevel" },
    { TIFFTAG_WHITELEVEL, -1, -1, TIFF_LONG, FIELD_CUSTOM, 0, 1, "WhiteLevel" }
};

static void register_dng_tags(TIFF *tif) {
    TIFFMergeFieldInfo(tif, dng_extra_fields, sizeof(dng_extra_fields) / sizeof(dng_extra_fields[0]));
}

int pd_export_dng(
    const char *raw_path,
    const char *profile_path,
    double strength,
    const char *output_dng_path
) {
    if (!raw_path || !output_dng_path) return -1;

    libraw_data_t *iprc = libraw_init(0);
    if (!iprc) return -1;
    if (libraw_open_file(iprc, raw_path) != LIBRAW_SUCCESS || libraw_unpack(iprc) != LIBRAW_SUCCESS) {
        libraw_close(iprc);
        return -2;
    }

    int raw_w = iprc->sizes.raw_width;
    int raw_h = iprc->sizes.raw_height;
    int top = iprc->sizes.top_margin;
    int left = iprc->sizes.left_margin;
    int vis_w = iprc->sizes.width;
    int vis_h = iprc->sizes.height;

    if (vis_w <= 0 || vis_h <= 0 || left + vis_w > raw_w || top + vis_h > raw_h) {
        left = 0; top = 0; vis_w = raw_w; vis_h = raw_h;
    }
    // Zarovnání ořezu na sudé souřadnice kvůli zachování fáze Bayerovy masky (RGGB)
    if (left & 1) { left++; vis_w--; }
    if (top & 1)  { top++;  vis_h--; }
    if (vis_w & 1) vis_w--;
    if (vis_h & 1) vis_h--;

    float black = (float)iprc->color.black;
    if (black <= 0.0f) {
        black = (float)(iprc->color.cblack[0] + iprc->color.cblack[1] + iprc->color.cblack[2] + iprc->color.cblack[3]) * 0.25f;
    }
    float white = (float)iprc->color.maximum;
    if (white <= black) white = 16383.0f;

    PDSensorProfile prof;
    load_sensor_profile(profile_path, &prof);
    double lin_str = strength;
    denoise_bayer_raw(iprc->rawdata.raw_image, raw_w, raw_h, iprc->idata.filters, black, white, iprc->other.iso_speed, profile_path, &prof, lin_str);

    TIFFSetTagExtender(register_dng_tags);
    TIFF *tif = TIFFOpen(output_dng_path, "w");
    if (!tif) {
        libraw_close(iprc);
        return -3;
    }

    TIFFSetField(tif, TIFFTAG_IMAGEWIDTH, (uint32_t)vis_w);
    TIFFSetField(tif, TIFFTAG_IMAGELENGTH, (uint32_t)vis_h);
    TIFFSetField(tif, TIFFTAG_BITSPERSAMPLE, 16);
    TIFFSetField(tif, TIFFTAG_COMPRESSION, COMPRESSION_NONE);
    TIFFSetField(tif, TIFFTAG_PHOTOMETRIC, 32803); // CFA (Color Filter Array)
    TIFFSetField(tif, TIFFTAG_SAMPLESPERPIXEL, 1);
    TIFFSetField(tif, TIFFTAG_PLANARCONFIG, PLANARCONFIG_CONTIG);
    TIFFSetField(tif, TIFFTAG_SUBFILETYPE, 0);

    // Orientace podle LibRaw flip
    uint16_t orient = 1;
    if (iprc->sizes.flip == 3) orient = 3;
    else if (iprc->sizes.flip == 5) orient = 8;
    else if (iprc->sizes.flip == 6) orient = 6;
    TIFFSetField(tif, TIFFTAG_ORIENTATION, orient);

    uint8_t dng_ver[4] = {1, 4, 0, 0};
    uint8_t dng_bver[4] = {1, 1, 0, 0};
    TIFFSetField(tif, TIFFTAG_DNGVERSION, dng_ver);
    TIFFSetField(tif, TIFFTAG_DNGBACKWARDVERSION, dng_bver);

    char cam_model[128];
    snprintf(cam_model, sizeof(cam_model), "%s %s", iprc->idata.make, iprc->idata.model);
    TIFFSetField(tif, TIFFTAG_UNIQUECAMERAMODEL, cam_model);

    // Bayerova maska RGGB (0=R, 1=G, 2=B)
    uint16_t cfa_dim[2] = {2, 2};
    uint8_t cfa_pat[4] = {0, 1, 1, 2};
    if (iprc && iprc->idata.filters) {
        for (int i = 0; i < 4; i++) {
            int c = (iprc->idata.filters >> (i * 2)) & 3;
            cfa_pat[i] = (c == 0) ? 0 : ((c == 2) ? 2 : 1);
        }
    }
    TIFFSetField(tif, TIFFTAG_CFAREPEATPATTERNDIM, cfa_dim);
    TIFFSetField(tif, TIFFTAG_CFAPATTERN, 4, cfa_pat);

    float black_f = black;
    uint32_t white_u = (uint32_t)white;
    TIFFSetField(tif, TIFFTAG_BLACKLEVEL, 1, &black_f);
    TIFFSetField(tif, TIFFTAG_WHITELEVEL, 1, &white_u);

    // Barevná matice snímače (XYZ -> Camera)
    float cm1[9] = { 0.6722f, -0.0635f, -0.0963f, -0.4287f, 1.2460f, 0.2028f, -0.0908f, 0.2162f, 0.5668f };
    int has_cm = 0;
    for (int r = 0; r < 3; r++) {
        for (int c = 0; c < 3; c++) {
            if (fabsf(iprc->color.cam_xyz[r][c]) > 1e-5f) has_cm = 1;
        }
    }
    if (has_cm) {
        for (int r = 0; r < 3; r++) {
            for (int c = 0; c < 3; c++) {
                cm1[r * 3 + c] = iprc->color.cam_xyz[r][c];
            }
        }
    }
    TIFFSetField(tif, TIFFTAG_COLORMATRIX1, 9, cm1);
    TIFFSetField(tif, TIFFTAG_CALIBRATIONILLUMINANT1, 21); // D65

    // Vyvážení bílé (AsShotNeutral = 1 / cam_mul)
    float neutral[3] = { 0.5f, 1.0f, 0.6f };
    if (iprc->color.cam_mul[0] > 0.0f && iprc->color.cam_mul[1] > 0.0f && iprc->color.cam_mul[2] > 0.0f) {
        float g = iprc->color.cam_mul[1];
        neutral[0] = g / iprc->color.cam_mul[0];
        neutral[1] = 1.0f;
        neutral[2] = g / iprc->color.cam_mul[2];
    }
    TIFFSetField(tif, TIFFTAG_ASSHOTNEUTRAL, 3, neutral);

    uint16_t *raw = iprc->rawdata.raw_image;
    if (!raw) { TIFFClose(tif); libraw_close(iprc); return -5; }
    for (int y = 0; y < vis_h; y++) {
        uint16_t *row_ptr = raw + (size_t)(top + y) * raw_w + left;
        if (TIFFWriteScanline(tif, row_ptr, (uint32_t)y, 0) < 0) {
            TIFFClose(tif);
            libraw_close(iprc);
            return -4;
        }
    }

    TIFFClose(tif);
    libraw_close(iprc);
    return 0;
}
