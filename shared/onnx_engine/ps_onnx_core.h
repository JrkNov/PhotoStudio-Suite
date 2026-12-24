#ifndef PS_ONNX_CORE_H
#define PS_ONNX_CORE_H

#include <stdint.h>

int ps_onnx_has_cuda_support(void);
float ps_onnx_get_progress(void);
void ps_onnx_set_progress(float p);

int ps_onnx_denoise_bayer(
    const char *onnx_model_path,
    const char *profile_path,
    uint16_t *raw,
    int w,
    int h,
    unsigned int filters,
    float black,
    float white,
    float iso,
    double strength,
    double detail_preserve,
    int use_gpu
);

#endif
