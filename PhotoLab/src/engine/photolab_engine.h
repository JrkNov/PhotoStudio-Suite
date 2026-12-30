#ifndef PHOTOLAB_ENGINE_H
#define PHOTOLAB_ENGINE_H

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

#define PL_MAX_BRUSH_PTS 128
#define PL_MAX_PATH_PTS 32
typedef enum { PL_MASK_NONE = 0, PL_MASK_GRADIENT = 1, PL_MASK_RADIAL = 2, PL_MASK_BRUSH = 3, PL_MASK_LUMA_RANGE = 4, PL_MASK_PATH = 5 } PlMaskType;
typedef struct {
    int type, inverted;
    float opacity, mask_blur;
    int show_mask;
    float grad_x1, grad_y1, grad_x2, grad_y2;
    float rad_cx, rad_cy, rad_rx, rad_ry, rad_feather, rad_angle;
    int brush_count;
    float brush_hardness;
    float brush_x[PL_MAX_BRUSH_PTS], brush_y[PL_MAX_BRUSH_PTS], brush_r[PL_MAX_BRUSH_PTS];
    int path_count;
    float path_feather;
    float path_x[PL_MAX_PATH_PTS], path_y[PL_MAX_PATH_PTS];
    int param_enabled, combine_mode;
    float luma_min, luma_max, luma_feather;
    int hz_enabled;
    float hz_center, hz_width, hz_feather;
} PlModuleMask;

#define PL_MAX_EXTRA_LAYERS 8

typedef enum {
    PL_LAYER_EXPOSURE = 1,
    PL_LAYER_AGX = 2,
    PL_LAYER_LOCAL_CONTRAST = 3,
    PL_LAYER_DENOISE = 4,
    PL_LAYER_SHARPEN = 5,
    PL_LAYER_COLOR_BALANCE = 6
} PlLayerKind;

typedef struct {
    int enabled;
    int kind;           /* PlLayerKind */
    float p1;           /* exp_ev / agx_contrast / lc_amount / denoise_luma / sharp_amount */
    float p2;           /* exp_highlights / agx_white_ev / lc_radius / denoise_chroma / sharp_radius */
    float p3;           /* exp_shadows / agx_black_ev / 0 / 0 / sharp_threshold */
    float p4;           /* exp_black / agx_punch / 0 / 0 / 0 */
    PlModuleMask mask;
} PlExtraLayer;

typedef struct {
    /* 0. AI Sensor Denoise (RAW Bayer) */
    int ai_denoise_mode;      /* 0 = Off, 1 = Export Only, 2 = Active in Preview */
    float ai_denoise_strength;/* 0.0 .. 1.0 (vychozi 0.55) */
    float ai_denoise_detail;  /* 0.0 .. 1.0 (vychozi 0.65) */

    /* 1. White Balance */
    int wb_enabled;
    float wb_temp;          /* Kelvin, vychozi 5500.0 */
    float wb_tint;          /* -1.0 .. +1.0 */

    /* 2. Denoise */
    int denoise_enabled;
    float denoise_luma;     /* 0.0 .. 1.0 */
    float denoise_chroma;   /* 0.0 .. 1.0 */
    float denoise_blotches;
    float denoise_diffuse; /* 0.0 .. 1.0 */
    PlModuleMask denoise_mask;

    /* 3. Lens Correction (Lensfun) */
    int cb_enabled;
    float cb_vibrance;
    float cb_saturation;
    float cb_shadows_warm;
    float cb_highlights_warm;
    PlModuleMask cb_mask;

    int lens_enabled;
    int lens_distortion;
    int lens_vignetting;
    int lens_tca;

    /* 4. Exposure */
    int exp_enabled;
    float exp_ev;           /* -5.0 .. +5.0 EV */
    float exp_black;        /* -0.1 .. +0.1 */
    float exp_highlights;   /* -1.0 .. +1.0 */
    float exp_shadows;      /* -1.0 .. +1.0 */
    PlModuleMask exp_mask;

    /* 5. AgX Tone Mapping */
    int agx_enabled;
    float agx_contrast;     /* 0.5 .. 2.0, vychozi 1.0 */
    float agx_white_ev;     /* +1.0 .. +6.5 EV, vychozi 4.0 */
    float agx_black_ev;     /* -12.0 .. -2.0 EV, vychozi -8.0 */
    float agx_punch;        /* 0.0 .. 1.0 (zachovani sytosti) */
    float agx_shoulder;
    float agx_vignette;     /* 0.0 .. 1.0 (mekkost dojezdu svetel) */
    PlModuleMask agx_mask;

    /* 6. Local Contrast */
    int lc_enabled;
    float lc_amount;        /* -1.0 .. +1.0 */
    float lc_radius;        /* 5.0 .. 100.0 px */
    PlModuleMask lc_mask;

    /* 7. Sharpen */
    int sharp_enabled;
    float sharp_amount;     /* 0.0 .. 2.0 */
    float sharp_radius;     /* 0.5 .. 4.0 px */
    float sharp_threshold;  /* 0.0 .. 0.2 */
    PlModuleMask sharp_mask;

    /* 8. Rotate & Perspective */
    int geom_enabled;
    float rotate_deg;       /* -45.0 .. +45.0 */
    float persp_v;          /* -1.0 .. +1.0 */
    float persp_h;          /* -1.0 .. +1.0 */

    /* Extra vrstvy (vice instanci modulu s maskami) */
    int extra_count;
    PlExtraLayer extra_layers[PL_MAX_EXTRA_LAYERS];

    /* 9. Crop (normalizovane souradnice 0.0 - 1.0) */
    int crop_enabled;
    float crop_x;
    float crop_y;
    float crop_w;
    float crop_h;
} PlParams;

typedef struct PlImageBuffer PlImageBuffer;

void pl_params_init_defaults(PlParams *p);
void pl_params_add_layer(PlParams *p, int kind);
void pl_params_remove_layer(PlParams *p, int idx);
void pl_params_clear_layers(PlParams *p);
void pl_params_set_layer(PlParams *p, int idx, const PlExtraLayer *layer);
void pl_compute_auto_agx(const PlImageBuffer *img, PlParams *p);
void pl_compute_wb_from_point(const PlImageBuffer *img, float nx, float ny, PlParams *p);
void pl_get_image_lens_info(const PlImageBuffer *img, char *out_buf, int buf_len);
void pl_get_image_ai_profile_info(const PlImageBuffer *img, char *out_buf, int buf_len);
const char* pl_engine_backend_info(void);
void pl_engine_set_gpu_enabled(bool enabled);

/* Nacteni RAW (LibRaw) nebo JPEG/PNG do linearniho 32-bit float RGBA bufferu */
PlImageBuffer* pl_load_image(const char *path, int max_long_edge);
PlImageBuffer* pl_load_image_oriented(const char *path, int max_long_edge, int exif_orientation);
PlImageBuffer* pl_load_image_with_params(const char *path, int max_long_edge, int exif_orientation, const PlParams *params, bool is_export);
PlImageBuffer* pl_bake_geometry(const PlImageBuffer *src, const PlParams *params);
PlImageBuffer* pl_downsample_buffer(const PlImageBuffer *src, int max_long_edge);
void pl_preview_mask_overlay(const PlImageBuffer *src, const PlModuleMask *m, const PlParams *params, uint8_t *bgra, int w, int h);
void pl_adopt_orig_buffer(PlImageBuffer *dst, PlImageBuffer *src);
void pl_free_image(PlImageBuffer *buf);
void pl_set_cache_max_mpix(int mpix);
void pl_release_gpu_cache(void);
void pl_trim_heap(void);
void pl_init_memory_tuning(void);
int pl_image_width(const PlImageBuffer *buf);
int pl_image_height(const PlImageBuffer *buf);

/* Spusteni kompletni 32-bit linearni pipeline a zapis 8-bit sRGB (RGB24 nebo BGRA32 pro Cairo) */
bool pl_process_to_bgra(const PlImageBuffer *src, const PlParams *params, uint8_t *out_bgra, int *out_w, int *out_h);
bool pl_process_roi_to_bgra(const PlImageBuffer *src, const PlParams *params, int rx, int ry, int rw, int rh, uint8_t *out_bgra, int *out_w, int *out_h);
bool pl_export_image_ex(const char *src_path, const char *dst_path, const PlParams *params, int format, int quality, int max_w, int max_h, bool allow_upscale, bool lanczos, int exif_orientation);
bool pl_export_jpeg(const char *src_path, const char *dst_jpeg_path, const PlParams *params, int jpeg_quality);

#ifdef __cplusplus
}
#endif

#endif
