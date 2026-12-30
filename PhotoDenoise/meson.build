project('photodenoise', ['vala', 'c'],
  version: '0.1.0',
  default_options: ['warning_level=2', 'c_std=c11', 'optimization=3']
)

cc = meson.get_compiler('c')
m_dep = cc.find_library('m', required: true)
omp_dep = dependency('openmp', required: false)
ocl_dep = dependency('OpenCL', required: false)
ort_dep = dependency('libonnxruntime', required: false)

c_flags = ['-O3', '-march=native']
engine_deps = [dependency('libraw'), dependency('libtiff-4'), m_dep, omp_dep]

if ocl_dep.found()
  c_flags += ['-DHAVE_OPENCL']
  engine_deps += [ocl_dep]
endif
if ort_dep.found()
  c_flags += ['-DHAVE_ONNXRUNTIME']
  engine_deps += [ort_dep]
endif

gtk4_dep = dependency('gtk4')
adw_dep = dependency('libadwaita-1')
gio_unix_dep = dependency('gio-unix-2.0')
gexiv2_dep = dependency('gexiv2')
json_dep = dependency('json-glib-1.0')

vapi_dir = meson.current_source_dir() / 'src' / 'engine'

engine_lib = static_library('photodenoise_engine',
  'src/engine/photodenoise_engine.c',
  'src/engine/pd_onnx.c',
  dependencies: engine_deps,
  c_args: c_flags
)

engine_dep = declare_dependency(
  link_with: engine_lib,
  include_directories: include_directories('src/engine')
)

executable('photodenoise',
  'src/main.vala',
  'src/about_dialog.vala',
  'src/xmp_helper.vala',
  'src/help_dialog.vala',
  'src/models.vala',
  'src/lighttable_view.vala',
  'src/detail_view.vala',
  'src/calibrate_view.vala',
  'src/export_dialog.vala',
  dependencies: [
    gtk4_dep,
    adw_dep,
    gio_unix_dep,
    gexiv2_dep,
    json_dep,
    engine_dep,
    meson.get_compiler('vala').find_library('photodenoise_engine', dirs: vapi_dir)
  ],
  vala_args: ['--vapidir=' + vapi_dir],
  c_args: ['-Wno-unused-but-set-variable', '-Wno-deprecated-declarations', '-Wno-discarded-qualifiers', '-Wno-incompatible-pointer-types'],
  install: true
)

install_data('data/cz.jirka.photodenoise.svg', install_dir: get_option('datadir') / 'icons' / 'hicolor' / 'scalable' / 'apps')
install_data('data/cz.jirka.photodenoise.desktop', install_dir: get_option('datadir') / 'applications')
install_data(['tools/train_sensor_onnx.py', 'tools/onnx_gpu_worker.py'], install_dir: get_option('datadir') / 'photodenoise')
