project('photoleader', 'vala', 'c', version: '0.1.0')

cc = meson.get_compiler('c')

dependencies = [
    dependency('gtk4'),
    dependency('libadwaita-1'),
    dependency('gexiv2'),
    dependency('json-glib-1.0'),
    dependency('sqlite3'),
    dependency('shumate-1.0'),
    cc.find_library('m', required: false),
]

sources = files(
    'src/main.vala',
  'src/about_dialog.vala',
  'src/xmp_helper.vala',
    'src/config.vala',
    'src/models.vala',
    'src/database.vala',
    'src/metadata_writer.vala',
    'src/tag_inspector.vala',
    'src/sidebar_view.vala',
    'src/grid_view.vala',
  'src/list_view.vala',
    'src/detail_view.vala',
    'src/map_view.vala',
    'src/import_rename_dialog.vala',
    'src/help_dialog.vala',
)

executable(
    'photoleader',
    sources,
    dependencies: dependencies,
    c_args: ['-Wno-unused-but-set-variable', '-Wno-deprecated-declarations', '-Wno-discarded-qualifiers', '-Wno-incompatible-pointer-types'],
    install: false
)
