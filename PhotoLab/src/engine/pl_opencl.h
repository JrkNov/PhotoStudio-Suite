#ifndef PL_OPENCL_H
#define PL_OPENCL_H
#include <stdbool.h>
#include "photolab_engine.h"

bool pl_cl_init(void);
void pl_cl_release_buffers(void);
const char* pl_cl_device_name(void);
bool pl_cl_is_available(void);
void pl_cl_set_enabled(bool enabled);
bool pl_cl_begin_frame(float *rgba, int w, int h);
bool pl_cl_end_frame(float *rgba, int w, int h);
bool pl_cl_render_to_bgra(int w, int h, float cx0, float cy0, float cw, float ch, uint8_t *out_bgra, int dw, int dh);
bool pl_cl_run_tone_pipeline(float *rgba, int w, int h, const PlParams *p);
bool pl_cl_apply_masked_layer(float *rgba, const float *mask_map, int w, int h,
                              int exp_on, float exp_mul, float exp_black, float exp_hi, float exp_sh,
                              int agx_on, float agx_con, float agx_w_ev, float agx_b_ev, float agx_punch, float agx_sh,
                              int cb_on, float cb_vib, float cb_sat, float cb_sh_w, float cb_hi_w);
bool pl_cl_run_spatial_filter(float *rgba, const float *mask_map, int w, int h,
                              int mode, int rad, float p1, float p2, float p3);
bool pl_cl_run_wavelet_denoise(float *rgba, const float *mask_map, int w, int h, float luma, float chroma, float blotches);
#endif
