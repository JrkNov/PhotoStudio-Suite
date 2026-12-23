#ifndef PL_ONNX_H
#define PL_ONNX_H

#include <stdint.h>

int pl_onnx_denoise_bayer(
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

float pl_onnx_get_progress(void);
void pl_onnx_set_progress(float p);
#endif
