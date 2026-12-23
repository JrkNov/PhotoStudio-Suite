#ifndef PD_ONNX_H
#define PD_ONNX_H

#include <stdint.h>

int pd_onnx_has_cuda_support(void);

int pd_onnx_denoise_bayer(
    const char *onnx_path,
    const char *profile_path,
    uint16_t *bayer_data,
    int width,
    int height,
    unsigned int filters,
    float black_level,
    float white_level,
    float iso,
    float strength,
    float detail_preserve,
    int use_gpu
);

#endif
