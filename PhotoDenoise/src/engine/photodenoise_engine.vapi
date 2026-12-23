[CCode (cheader_filename = "photodenoise_engine.h")]
namespace PDEngine {
    [CCode (cname = "PDProgressCallback", instance_pos = 2.9)]
    public delegate void ProgressCallback (double progress, string status);

    [CCode (cname = "pd_engine_version")]
    public int get_version ();

    [CCode (cname = "pd_extract_thumbnail")]
    public uint8* extract_thumbnail (string filepath, out int out_len, out int out_flip);

    [CCode (cname = "pd_read_raw_info")]
    public int read_raw_info (string filepath, uint8[] out_camera, out int out_iso);

    [CCode (cname = "pd_read_raw_details")]
    public int read_raw_details (string filepath, uint8[] out_camera, out int out_iso, out float out_shutter, out int out_w, out int out_h);

    [CCode (cname = "pd_has_gpu_support")]
    public int has_gpu_support ();

    [CCode (cname = "pd_set_use_gpu")]
    public void set_use_gpu (int use_gpu);

    [CCode (cname = "pd_get_use_gpu")]
    public int get_use_gpu ();

    [CCode (cname = "pd_get_gpu_name")]
    public void get_gpu_name (uint8[] out_name);

    [CCode (cname = "pd_set_detail_preservation")]
    public void set_detail_preservation (double detail_preserve);

    [CCode (cname = "pd_calibrate_sensor")]
    public int calibrate_sensor (
        string camera_model,
        [CCode (array_length = false)] string[] dark_paths, int num_darks,
        [CCode (array_length = false)] string[] clean_paths,
        [CCode (array_length = false)] string[] noisy_paths, int num_pairs,
        string output_profile_path,
        ProgressCallback? progress_cb
    );

    
    [CCode (cname = "pd_render_preview_pair")]
    public int render_preview_pair (
        string raw_path,
        string? profile_path,
        double strength,
        int max_dim,
        out uint8* out_before,
        out uint8* out_after,
        out int out_w,
        out int out_h
    );

    
    [CCode (cname = "pd_export_dng")]
    public int export_dng (
        string raw_path,
        string? profile_path,
        double strength,
        string output_dng_path
    );

    [CCode (cname = "pd_free_buffer")]
    public void free_buffer (void* ptr);
}
