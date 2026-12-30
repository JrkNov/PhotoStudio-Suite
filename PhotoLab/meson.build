project('photolab', 'vala', 'c', version: '0.1.0')

cc = meson.get_compiler('c')

c_deps = [
    dependency('glib-2.0'),
    dependency('gdk-pixbuf-2.0'),
    dependency('libraw'),
    dependency('lensfun'),
    dependency('OpenCL', required: false),
    dependency('openmp', required: false),
    dependency('libonnxruntime', required: false),
    cc.find_library('m', required: false),
    cc.find_library('dl', required: false),
]

pl_engine_lib = static_library(
    'pl_engine',
    'src/engine/photolab_engine.c',
    'src/engine/photolab_engine.h', 'src/engine/pl_masks.c', 'src/engine/pl_opencl.c', 'src/engine/pl_onnx.c',
    include_directories: include_directories('src/engine'),
    dependencies: c_deps,
    c_args: cc.has_header('onnxruntime_c_api.h', dependencies: dependency('libonnxruntime', required: false)) ? ['-DHAVE_ONNXRUNTIME=1'] : []
)

vala_deps = [
    dependency('gtk4'),
    dependency('libadwaita-1'),
    dependency('gexiv2'),
    dependency('json-glib-1.0'),
]

executable(
    'photolab',
    'src/main.vala',
  'src/about_dialog.vala',
  'src/xmp_helper.vala',
    'src/models.vala',
    'src/lighttable_view.vala',
    'src/darkroom_view.vala',
  'src/export_dialog.vala',
  'src/copy_modules_dialog.vala',
  'src/user_presets.vala',
  'src/help_dialog.vala',
    include_directories: include_directories('src/engine'),
    dependencies: vala_deps,
    link_with: pl_engine_lib,
    c_args: ['-Wno-unused-but-set-variable', '-Wno-deprecated-declarations', '-Wno-discarded-qualifiers', '-Wno-incompatible-pointer-types'],
    install: false
)
