#include "../../../shared/onnx_engine/ps_onnx_core.c"

float pl_onnx_get_progress(void) { return ps_onnx_get_progress(); }
void pl_onnx_set_progress(float p) { ps_onnx_set_progress(p); }
int pl_onnx_has_cuda_support(void) { return ps_onnx_has_cuda_support(); }
int pl_onnx_denoise_bayer(
    const char *onnx_model_path, const char *profile_path, uint16_t *raw,
    int w, int h, unsigned int filters, float black, float white, float iso,
    double strength, double detail_preserve, int use_gpu
) {
    return ps_onnx_denoise_bayer(onnx_model_path, profile_path, raw, w, h, filters, black, white, iso, strength, detail_preserve, use_gpu);
}
