#ifndef PHOTODENOISE_ENGINE_H
#define PHOTODENOISE_ENGINE_H

#include <stdint.h>

typedef void (*PDProgressCallback)(double progress, const char *status, void *user_data);

int pd_engine_version(void);
uint8_t* pd_extract_thumbnail(const char *filepath, int *out_len, int *out_flip);
int pd_read_raw_info(const char *filepath, char *out_camera, int cam_len, int *out_iso);
int pd_read_raw_details(const char *filepath, char *out_camera, int cam_len, int *out_iso, float *out_shutter, int *out_w, int *out_h);

int pd_has_gpu_support(void);
void pd_set_use_gpu(int use_gpu);
int pd_get_use_gpu(void);
void pd_get_gpu_name(char *out_name, int max_len);
void pd_set_detail_preservation(double detail_preserve);

int pd_calibrate_sensor(
    const char *camera_model,
    const char **dark_paths, int num_darks,
    const char **clean_paths, const char **noisy_paths, int num_pairs,
    const char *output_profile_path,
    PDProgressCallback progress_cb, void *user_data
);


// Vyvolá RAW s Neutral Camera Base a vrátí RGB8 buffery Před (out_before) a Po odšumování (out_after)
int pd_render_preview_pair(
    const char *raw_path,
    const char *profile_path,
    double strength,
    int max_dim,
    uint8_t **out_before,
    uint8_t **out_after,
    int *out_w,
    int *out_h
);


// Odšumí RAW podle profilu a uloží jako čistý 16-bit Bayer DNG soubor
int pd_export_dng(
    const char *raw_path,
    const char *profile_path,
    double strength,
    const char *output_dng_path
);

void pd_free_buffer(void *ptr);

#endif
