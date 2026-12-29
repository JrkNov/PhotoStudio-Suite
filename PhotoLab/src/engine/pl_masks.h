#ifndef PL_MASKS_H
#define PL_MASKS_H
#include "photolab_engine.h"
void pl_mask_init_defaults(PlModuleMask *m);
void pl_rgb_to_jzhz(float r, float g, float b, float *out_jz, float *out_hz_deg);
float pl_eval_mask_pixel(const PlModuleMask *m, float nx, float ny, int w, int h, float r, float g, float b);
float* pl_build_blurred_mask(const float *work_rgba, int w, int h, const PlModuleMask *m);
float* pl_build_blurred_mask_roi(const float *work_rgba, int w, int h, int rx, int ry, int fw, int fh, const PlModuleMask *m);
void pl_overlay_mask_bgra(uint8_t *bgra, const float *work_rgba, int w, int h, const PlModuleMask *m);
void pl_overlay_mask_bgra_crop(uint8_t *bgra, const float *work_rgba, int w, int h, float cx0, float cy0, float cw, float ch, int fw, int fh, const PlModuleMask *m);

void pl_mask_add_brush_pt(PlModuleMask *m, float nx, float ny, float r);
void pl_mask_clear_brush(PlModuleMask *m);
void pl_mask_add_path_pt(PlModuleMask *m, float nx, float ny);
void pl_mask_clear_path(PlModuleMask *m);
void pl_overlay_mask_rgba_to_bgra(uint8_t *bgra, const float *rgba, int w, int h, const PlModuleMask *m);

void pl_blur_mask_map(float *map, int w, int h, float mask_blur, int ref_w, int ref_h);
#endif
