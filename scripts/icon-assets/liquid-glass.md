# The Curfew app icon

The icon is Curfew's own sky in the last minutes before curfew. The sun rests on
the horizon and the sky steps away from it in flat bands, the way the app draws
it on Today and the lock. There are no gradients. Light uses the app's last hour
colors and Dark uses its dusk colors.

The shipping icon is the **Icon Composer document** at `Curfew/AppIcon.icon`.
The build picks it up through the `Curfew` synchronized group, and
`ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` points at it. `actool` compiles it
into the bundle's `Assets.car`, and the system cuts the rounded square.

## What is in the document

| Part    | Light     | Dark           | Where                                   |
| ------- | --------- | -------------- | --------------------------------------- |
| Far sky | `#4C3C8C` | `#27205B`      | `fill-specializations` in `icon.json`   |
| Bands   | `sky.png` | `sky-dark.png` | `image-name-specializations` on **Sky** |
| Sun     | `sun.png` | `sun-dark.png` | `image-name-specializations` on **Sun** |

The system swaps these with the person's Light or Dark setting, so Curfew runs no
code for it. The clear and tinted looks use `sky-tinted.png` and
`sun-tinted.png`, which are gray. The system colors them, and white comes out
brightest.

The bands sit at 0.16, 0.36, 0.56 and 0.76 on the five-stop ramps in
`HorizonPalette.standard`, so a change to those ramps means drawing the icon
again. Glass, shadow, shine and translucency are off, because the bands have to
stay flat and the horizon has to stay sharp at 16 pixels.

## Change the drawing

Edit the `app-icon-sky*.svg` and `app-icon-sun*.svg` files in this folder. Keep
the same shapes in every look and change only the colors. Export each at 1024 by
1024 pixels with a transparent background, to the picture of the same name in
`Assets`, such as `app-icon-sky-dark.svg` to `Assets/sky-dark.png`.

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

The first icon was an orange sun on a purple and orange gradient. The four
`curfew-icon-{dawn,day,dusk,night}.png` pictures and `generate-app-icon.swift`
come from an even earlier version that changed the Dock icon by the hour. They
are kept for reference and nothing uses them.
