project('photoprint', 'vala', 'c', version: '0.1.0')

dependencies = [
    dependency('gtk4'),
    dependency('libadwaita-1'),
    dependency('gexiv2'),
    dependency('json-glib-1.0'),
]

sources = files(
    'src/main.vala',
  'src/about_dialog.vala',
    'src/config.vala',
    'src/grid_view.vala',
    'src/detail_view.vala',
    'src/print_view.vala',
    'src/help_dialog.vala',
)

executable(
    'photoprint',
    sources,
    dependencies: dependencies,
    c_args: ['-Wno-unused-but-set-variable', '-Wno-deprecated-declarations', '-Wno-discarded-qualifiers', '-Wno-incompatible-pointer-types'],
    install: false
)
