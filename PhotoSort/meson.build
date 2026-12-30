project('photosort', 'vala', 'c', version: '0.1.0')

cc = meson.get_compiler('c')

dependencies = [
    dependency('gtk4'),
    dependency('libadwaita-1'),
    dependency('gexiv2'),
    dependency('json-glib-1.0'),
    cc.find_library('m', required: false),
]

sources = files(
    'src/main.vala',
  'src/about_dialog.vala',
  'src/xmp_helper.vala',
    'src/config.vala',
    'src/models.vala',
    'src/filmstrip_view.vala',
    'src/loupe_view.vala',
    'src/help_dialog.vala',
)

executable(
    'photosort',
    sources,
    dependencies: dependencies,
    c_args: ['-Wno-unused-but-set-variable', '-Wno-deprecated-declarations', '-Wno-discarded-qualifiers', '-Wno-incompatible-pointer-types'],
    install: false
)
