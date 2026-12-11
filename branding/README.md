# PingMe branding

**PingMe**  
Your inbox. Your AI. Your rules.  
An open-source project by Doko Technologies.

The Ping combines a purple rounded square, a white geometric P, and a lavender notification dot. Use the supplied geometry and colors for product branding.

| Asset | Use |
| --- | --- |
| [pingme-logo.svg](pingme-logo.svg) | Authoritative master for the full-color logo and macOS icon. The canvas outside the tile is transparent. |
| [pingme-mark.svg](pingme-mark.svg) | Tile-free P and dot for dark backgrounds. |
| [pingme-wordmark-light.svg](pingme-wordmark-light.svg) | Logo and dark wordmark for light backgrounds. |
| [pingme-wordmark-dark.svg](pingme-wordmark-dark.svg) | Logo and light wordmark for dark backgrounds. |
| [pingme-menu.svg](pingme-menu.svg) and [pingme-menu-paused.svg](pingme-menu-paused.svg) | Monochrome artwork for the menu bar. A filled dot denotes monitoring, and an outlined dot denotes paused. Use the generated 36 × 36 PNGs as 18-point macOS template images. |
| [pingme-logo.png](pingme-logo.png) | Transparent 1024 × 1024 raster export for the sidebar and other raster uses. |
| [PingMe.icns](PingMe.icns) | Dock, Finder, and the standard macOS About panel. Includes 16, 32, 128, 256, and 512-point artwork at 1× and 2×. |

| Color | Hex |
| --- | --- |
| Primary purple | `#6D28D9` |
| Accent violet | `#8B5CF6` |
| Lavender | `#C4B5FD` |
| Dark background | `#100E18` |
| Dark surface | `#1C1928` |
| Border | `#302A40` |

## Regenerate

Run `./branding/generate.sh` from the repository root with standalone Apple Command Line Tools or Xcode. It compiles a small Swift renderer using Core Graphics and ImageIO, derives the SVG variants from the master, and draws each icon representation at its target resolution. The renderer supports the flat geometry used by the master. It does not rasterize the separate text wordmarks.

Keep the generated PNG and ICNS files in source control. The normal app build copies the checked-in app resources, so it can build without running the generator.

## Asset provenance

The checked-in icon and logo variants derive from the repository's PingMe SVG master. The wordmarks reference system fonts without bundling font files. The app uses Apple's system symbols and frameworks through macOS. The repository license covers the project artwork subject to maintainer confirmation before publication.
