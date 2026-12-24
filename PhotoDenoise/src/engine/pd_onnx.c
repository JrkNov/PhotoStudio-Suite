#include "../../../shared/onnx_engine/ps_onnx_core.c"

int pd_onnx_has_cuda_support(void) { return ps_onnx_has_cuda_support(); }
int pd_onnx_denoise_bayer(
    const char *onnx_path, const char *profile_path, uint16_t *bayer_data,
    int width, int height, unsigned int filters, float black_level, float white_level, float iso,
    float strength, float detail_preserve, int use_gpu
) {
    return ps_onnx_denoise_bayer(onnx_path, profile_path, bayer_data, width, height, filters, black_level, white_level, iso, (double)strength, (double)detail_preserve, use_gpu);
}
