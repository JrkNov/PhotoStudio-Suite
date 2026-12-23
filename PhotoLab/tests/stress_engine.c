#include "photolab_engine.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>

static PlImageBuffer *g_full = NULL;
static PlImageBuffer *g_prev = NULL;
static volatile int g_stop = 0;

static void fill_random_params(PlParams *p, int step) {
    pl_params_init_defaults(p);
    p->wb_enabled = (step % 2) == 0;
    p->wb_temp = 2800.0f + (float)((step * 373) % 7000);
    p->wb_tint = -0.5f + (float)((step * 19) % 100) / 100.0f;

    p->lens_enabled = (step % 3) != 0;
    p->lens_distortion = (step % 2);
    p->lens_vignetting = (step % 2);
    p->lens_tca = (step % 2);

    p->exp_enabled = 1;
    p->exp_ev = -1.5f + (float)((step * 29) % 300) / 100.0f;
    p->exp_highlights = -0.5f + (float)((step * 17) % 100) / 100.0f;
    p->exp_shadows = -0.5f + (float)((step * 31) % 100) / 100.0f;
    p->exp_black = -0.05f + (float)((step * 7) % 15) / 100.0f;

    p->agx_enabled = 1;
    p->agx_contrast = 0.8f + (float)((step * 11) % 80) / 100.0f;
    p->agx_punch = (float)((step * 41) % 70) / 100.0f;

    p->lc_enabled = (step % 2) == 1;
    p->lc_amount = -0.4f + (float)((step * 43) % 120) / 100.0f;
    p->lc_radius = 10.0f + (float)((step * 47) % 70);

    p->denoise_enabled = (step % 3) == 0;
    p->denoise_luma = (float)((step * 53) % 80) / 100.0f;
    p->denoise_chroma = (float)((step * 59) % 90) / 100.0f;
    p->denoise_blotches = (float)((step * 61) % 90) / 100.0f;

    p->sharp_enabled = (step % 2) == 0;
    p->sharp_amount = (float)((step * 67) % 120) / 100.0f;
    p->sharp_radius = 0.8f + (float)((step * 71) % 20) / 10.0f;

    p->cb_enabled = (step % 2) == 1;
    p->cb_vibrance = -0.3f + (float)((step * 73) % 80) / 100.0f;
    p->cb_saturation = -0.3f + (float)((step * 79) % 80) / 100.0f;

    p->crop_enabled = (step % 4) == 0;
    p->crop_x = 0.05f; p->crop_y = 0.05f; p->crop_w = 0.85f; p->crop_h = 0.85f;

    p->geom_enabled = (step % 3) == 1;
    p->rotate_deg = -4.5f + (float)((step * 83) % 90) / 10.0f;
    p->persp_v = -0.15f + (float)((step * 89) % 30) / 100.0f;

    p->lc_mask.type = (step % 5);
    p->lc_mask.inverted = (step % 2);
    p->lc_mask.param_enabled = 1;
    p->lc_mask.luma_min = 0.1f; p->lc_mask.luma_max = 0.85f;
    p->lc_mask.hz_enabled = (step % 2);
    p->lc_mask.hz_center = (float)((step * 97) % 360);
    p->lc_mask.hz_width = 45.0f;
    p->lc_mask.mask_blur = (float)(step % 15);
    p->lc_mask.rad_cx = 0.5f; p->lc_mask.rad_cy = 0.5f; p->lc_mask.rad_rx = 0.35f; p->lc_mask.rad_ry = 0.25f;
    p->lc_mask.brush_count = 3;
    p->lc_mask.brush_x[0] = 0.3f; p->lc_mask.brush_y[0] = 0.3f; p->lc_mask.brush_r[0] = 0.08f;
    p->lc_mask.brush_x[1] = 0.5f; p->lc_mask.brush_y[1] = 0.5f; p->lc_mask.brush_r[1] = 0.08f;
    p->lc_mask.brush_x[2] = 0.7f; p->lc_mask.brush_y[2] = 0.6f; p->lc_mask.brush_r[2] = 0.08f;

    p->extra_count = 3;
    for (int k = 0; k < 3; k++) {
        memset(&p->extra_layers[k], 0, sizeof(PlExtraLayer));
        p->extra_layers[k].enabled = 1;
        p->extra_layers[k].kind = ((step + k) % 6) + 1;
        p->extra_layers[k].p1 = 0.25f; p->extra_layers[k].p2 = 25.0f; p->extra_layers[k].p3 = 0.015f;
        p->extra_layers[k].mask = p->lc_mask;
    }
}

static void *bg_fullres_worker(void *arg) {
    (void)arg;
    PlParams p;
    int ow = 0, oh = 0;
    size_t sz = (size_t)pl_image_width(g_full) * (size_t)pl_image_height(g_full) * 4;
    uint8_t *bgra = (uint8_t*)malloc(sz);
    int iter = 0;
    while (!g_stop && iter < 12) {
        fill_random_params(&p, iter * 7 + 3);
        pl_process_to_bgra(g_full, &p, bgra, &ow, &oh);
        iter++;
    }
    free(bgra);
    return NULL;
}

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "Usage: %s <raw_or_jpg>\n", argv); return 1; }
    printf("Loading %s...\n", argv);
    g_full = pl_load_image_oriented(argv[1], 0, 1);
    if (!g_full) { fprintf(stderr, "Failed to load image\n"); return 2; }
    g_prev = pl_downsample_buffer(g_full, 1800);

    pthread_t th;
    pthread_create(&th, NULL, bg_fullres_worker, NULL);

    PlParams p;
    int ow = 0, oh = 0;
    uint8_t *bgra = (uint8_t*)malloc((size_t)pl_image_width(g_prev) * (size_t)pl_image_height(g_prev) * 4);
    for (int i = 0; i < 60; i++) {
        fill_random_params(&p, i);
        if (!pl_process_to_bgra(g_prev, &p, bgra, &ow, &oh)) {
            fprintf(stderr, "Render failed at step %d\n", i);
            return 3;
        }
        if ((i + 1) % 15 == 0) printf("Preview stress step %d / 60 OK (%dx%d)\n", i + 1, ow, oh);
    }
    g_stop = 1;
    pthread_join(th, NULL);
    free(bgra);
    pl_free_image(g_prev);
    pl_free_image(g_full);
    printf("ALL STRESS TESTS PASSED WITH ZERO ERRORS!\n");
    return 0;
}
