# The Curfew app icon

The icon is a square window with a white sash across it, with the sun setting into the sea behind it. In Light mode
the wall around the window is ivory and the sky is bright. In Dark mode the wall
is navy and the sky is darker.

The shipping icon is the **Icon Composer document** at `Curfew/AppIcon.icon`.
The build picks it up through the `Curfew` synchronized group, and
`ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` points at it. `actool` compiles it
into the bundle's `Assets.car`, and the system cuts the rounded square.

## What is in the document

| Part   | Light                              | Dark                               | Where                                          |
| ------ | ---------------------------------- | ---------------------------------- | ---------------------------------------------- |
| Wall   | `#FCF9F4` at the top to `#EFE9DF`  | `#363F5D` at the top to `#252E48`  | `fill-specializations` in `icon.json`          |
| Window | `Assets/window.png`                | `Assets/window-dark.png`           | `image-name-specializations` on the one layer  |

The system swaps the two with the person's Light or Dark setting, so Curfew runs
no code for it. The clear and tinted looks both use `Assets/window-tinted.png`, a
gray drawing. The system colors it, and white comes out brightest. Its sky is much
darker than its sun, because in the dark tinted look white only becomes the tint
color itself.

The window is one flat layer. Glass, shadow, shine and translucency are off,
because the sky, sun and sea are colors and the horizon has to stay sharp at
16 pixels.

## Change the window

Edit `app-icon-window.svg`, `app-icon-window-dark.svg` and
`app-icon-window-tinted.svg` in this folder. Keep the same shapes in all three, and
change only the colors between them. Export each at 1024 by 1024 pixels with a
transparent background, to the picture of the same name in `Assets`, such as
`Assets/window-dark.png`.

Then compile the document to check it:

```sh
mkdir -p /tmp/out
xcrun actool Curfew/AppIcon.icon --compile /tmp/out --app-icon AppIcon \
  --platform macosx --minimum-deployment-target 26.0 \
  --output-partial-info-plist /tmp/out/p.plist
```

Open the document in **Icon Composer** (Xcode → Open Developer Tool → Icon
Composer) to see the clear and tinted looks.

The Chrome extension icons are made from this document. Run
`swift scripts/generate-extension-icons.swift` after every change. The website's
`favicon.png` and `apple-touch-icon.png` in `landing/public/images` show the same
light icon as a full square. The Android app keeps its own copy of the drawing.

## Earlier icons

Curfew's first icon was an orange sun on a purple and orange sky. The four
`curfew-icon-{dawn,day,dusk,night}.png` pictures and `generate-app-icon.swift`
come from an even earlier version that changed the Dock icon by the hour. They
are kept for reference and nothing uses them.
