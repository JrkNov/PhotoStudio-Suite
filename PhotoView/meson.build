project('photoview', 'vala', 'c', version: '3.0.0')
cc = meson.get_compiler('c')
dependencies = [
    dependency('gtk4'),
    dependency('libadwaita-1'),
    dependency('gexiv2'),
    cc.find_library('m', required: false),
]
executable('photoview', files('src/main.vala',
  'src/about_dialog.vala',
  'src/about_dialog.vala', 'src/models.vala', 'src/detail_view.vala', 'src/help_dialog.vala'), dependencies: dependencies, install: false)
