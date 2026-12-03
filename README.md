# SliceSeal

**Hide a message inside a 3D print.**

SliceSeal is a plugin for PrusaSlicer 3. You type a sentence, add a logo if you want, and the plugin carves both *inside* the model as closed air pockets. From the outside nothing changes. The message only shows up in the slice preview, level by level, and then the printer covers it.

I made it to write a thank you inside the heart of the life-size NOBody in the Prusa Gallery in Prague.

![Logo and text inside a heart, seen in the slice preview](docs/img/message-in-slice.png)

## What you need

- Windows 10 or 11
- [PrusaSlicer 3.0.0-alpha11](https://github.com/prusa3d/PrusaSlicer/releases/tag/version_3.0.0-alpha11) or later. Plugins don't exist in PrusaSlicer 2.
- [Node.js LTS](https://nodejs.org), used to read your models. Logos work without it.

## Install

1. Download this repo: **Code > Download ZIP**, then extract it. Or `git clone https://github.com/collecticraft-sudo/sliceseal-plugin.git`.
2. Double-click `install.cmd`. It copies the plugin into PrusaSlicer and puts one icon on your desktop, **SliceSeal - drop here**.
3. In PrusaSlicer: **Menu > Plugins > Rescan Plugins**.

Keep the folder: the desktop icon uses the scripts inside it.

Without the script: **Menu > Plugins > Show User Plugins Folder**, copy `com.collecticraft.sliceseal` in there, then **Rescan Plugins**. This way you get the test on a cube, but not the desktop icon.

## Use it

1. **Drop your logo** (`.svg`) on the desktop icon. Once is enough. Skip this if you only want text.
2. **Drop your model** on the same icon: `.stl`, `.obj`, or a PrusaSlicer project saved as `.3mf`.
3. In PrusaSlicer: **Menu > Plugins > SliceSeal > Hide a message in your model**, type your message, press **Run**. The model appears on the bed with the message already inside.
4. **Slice**, press **1** for the top view and drag the layer slider down until you see it.

To get an STL with the message inside, save the project and drop that `.3mf` on the icon. Don't use *Export as STL* from PrusaSlicer: on meshes with small defects it exports the file without the message, and without telling you.

Want a quick test first? **Plugins > SliceSeal > Test on a cube** adds a cube with the message inside. Empty the logo field if you haven't dropped a logo yet.

![The SliceSeal menu in PrusaSlicer](docs/img/menu.png)

![The SliceSeal window](docs/img/message-window.png)

In the window, `auto` means the last model or logo you dropped on the icon. Leave the logo field empty for text only. Use `|` to start a new line: each line goes at a different height inside the model. The two sizes are the biggest you want, in mm.

## Good to know

- The two sizes are maximums. If there isn't enough room, SliceSeal makes the message smaller until it has 3 mm of solid material on every side.
- If even the smallest size doesn't fit, it doesn't touch your model and writes the reason on the bed.
- It needs solid models. Vases, cups and thin shells don't have enough room inside.
- It's a watermark, not a lock. Anyone with a 3D modeling program can fill the pockets.
- To check a file, drop the STL on `check_message.cmd`.

## Licence

The code is GPL-3.0-or-later, see [COPYING](COPYING). The CollectiCraft name and logos, including the ones you see in the screenshots, are not covered by it.

Made by [CollectiCraft](https://www.instagram.com/collecticraft/).
