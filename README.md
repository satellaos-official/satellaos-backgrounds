<h1 align="center">satellaos-backgrounds</h1>

<p align="center">
  The default wallpapers of SatellaOS.<br>
  Available in light and dark variants.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue.svg"></a>
  <img alt="Formats: PNG, SVG" src="https://img.shields.io/badge/formats-PNG%20%7C%20SVG-orange.svg">
  <img alt="Platform: Linux" src="https://img.shields.io/badge/platform-Linux-lightgrey.svg">
</p>

## Wallpapers

| Name | For | Formats |
|---|---|---|
| `satellaos-default-{light,dark}` | Users | PNG, SVG |
| `satellaos-default-{light,dark}-abstract` | Users | PNG |
| `satellaos-minimalist-{light,dark}` | Users | PNG, SVG |
| `satellaos-minimalist-{light,dark}-abstract` | Users | PNG |
| `satellaos-root-{light,dark}` | Root | PNG, SVG |

PNG files are 1366x768.

## Installation

```sh
git clone https://github.com/satellaos-official/satellaos-backgrounds.git
cd satellaos-backgrounds
./build.sh --depends
./build.sh --package --install
./build.sh --package --reinstall
```

Debian, Arch and RHEL based distributions are supported. Run `./build.sh --help` for all options.

The wallpapers are installed to `/usr/share/satellaos-backgrounds/`. Your current wallpaper
is not changed; pick one in your desktop settings.

## Contributing

See [GUIDE.md](GUIDE.md) to modify or repackage the project.

## License

[MIT](LICENSE) © 2026 SatellaOS Official
