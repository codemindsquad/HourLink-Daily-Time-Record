# HourLink logo

A simple white clock and chain link on a blue background represents recorded hours and connection with friends.

- `hourlink-512.png`: the requested 512 x 512 pixel artwork.
- `hourlink.ico`: a Windows icon containing 16, 24, 32, 48, 64, 128 and 256 pixel images.
- `hourlink-master.png`: original generated artwork for future exports.

Standard ICO directory dimensions support up to 256 x 256 pixels. The 512 pixel version is supplied as PNG to preserve its actual dimensions. See [Microsoft's ICO format explanation](https://devblogs.microsoft.com/oldnewthing/20101018-00/?p=12513).

The artwork was made with the built-in image generation tool. Exporting only resized and converted the generated artwork; the symbol and colors were retained.

## Generation prompt

```text
Use case: logo-brand
Asset type: app icon for HourLink: Daily Time Record, a friendly mobile app for recording work hours and connecting with friends.
Primary request: Create one very simple, polished square app icon. Combine an easily recognizable round clock with a single interlocking chain link into one unified, bold symbol, representing time and connection. Two clean clock hands only; no numbers or tick marks. Keep the symbol optically centered with generous clear space.
Style: crisp flat geometric logo with consistent thick rounded strokes and a strong silhouette that stays legible at small app-icon sizes. Restrained two-color palette with a bright light symbol and one calm solid-color background.
Composition: a full-bleed square background reaching all four canvas edges, the symbol occupying about 65 percent of the canvas, front-facing. Deliver a single square icon image suitable for a 512 by 512 pixel master.
Avoid: text, letters, wordmarks, gradients, shadows, textures, 3D, mockups, device frames, extra icons, decorative details, border around the image, and watermarks.
```

## Re-export

Run on Windows with PowerShell. Use a new output directory to avoid overwriting existing artwork:

```powershell
.\tool\export_hourlink_icon.ps1 -SourcePath .\assets\branding\hourlink-master.png -OutputDirectory .\assets\branding\v2
```

The exporter checks every included icon size using the Windows icon loader.
