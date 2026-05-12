# Cacko 1.23 Compare — Apps, Applets, Visuals

## Baseline

Source used for comparison:

- `c8x0-rootfs.public.1.23/base/home/QtPalmtop/apps`
- `c8x0-rootfs.public.1.23/base/root_cramfs/usr/QtPalmtop.rom/plugins/applets`
- `c8x0-rootfs.public.1.23/base/home/zaurus/Settings/{qpe.conf,Launcher.conf}`
- `c8x0-rootfs.public.1.23/base/home/QtPalmtop/etc/{colors,zthemes,zstyles}`
- `c8x0-rootfs.public.1.23/base/root_cramfs/usr/QtPalmtop.rom/pics144`

## Stock Cacko 1.23 Apps

Major stock categories and user-visible apps:

- `Applications`: `calculator`, `citytime`, `clock`, `embeddedkonsole`, `filesearch`, `hancomsheet`, `hancomword`, `helpbrowser`, `mc`
- `Multimedia`: `kino2`, `movieplayer`, `musicplayer`, `photostorage`, `presenter`, `voicerec`, `zimager`
- `Network`: `qtmail`, `netfront3`, `opera`, `wlanmon`
- `Pim`: `addressbook`, `datebook`, `textedit`, `todo`
- `Settings`: `Appearance`, `Calibrate`, `CyrKeyboard`, `LUSScreenSaverUtil`, `Light`, `Security`, `appskey`, `backup`, `datetime`, `irrecv`, `keyhelperconf`, `mirror`, `netsetup`, `qinstall`, `qtsamba`, `quit`, `ssoundconf`, `sysinfo`, `tabconf`, `zaureceive`, `zmigration`

## Current Stage vs Stock

Current stage is more Opie-centric and differs from stock in three ways:

- Uses `1Pim` and `Opie-SH` apps that were not part of stock Cacko home screen layout.
- Has Opie applets (`battery`, `home`, `rotate`, `clipboard`, `restartapplet2`) instead of stock Sharp/Cacko applets.
- Lacks most of the stock appearance resource bundle from `colors`, `zthemes`, `zstyles`, and stock wallpapers.

## Stock Applets Missing In Current Stage

These were present in stock Cacko 1.23 but are not present in the current stage:

- `libappletmonapplet`
- `libcardmonapplet`
- `libcombbatteryapplet`
- `libinputhelperapplet`
- `libkbdapplet`
- `liblusscreensaver`
- `libmemoryapplet`
- `libnetmonapplet`

These are the best candidates if we want a more stock-like taskbar/status area.

## Visual Resources Worth Reusing

Confirmed stock resources:

- Wallpapers: `wallpaper/default.png`, `wallpaper/water.png`, `wallpaper/cacko.png`
- Launcher chrome: `sidebar.png`, `start_button.png`
- Root-level stock icons: `AddressBook.png`, `Appearance.png`, `Calculator.png`, `Clock.png`, `DateTime.png`, `HelpBrowser.png`, `Language.png`, `Light.png`, `Security.png`, `Sound.png`, `SystemInfo.png`, `TextEditor.png`
- Theme configs: `zthemes/*.theme`
- Style configs: `zstyles/*.style`
- Color schemes: `colors/*.scheme`

Stock user settings also confirm:

- active wallpaper path `wallpaper/cacko`
- forced VGA enabled in `Launcher.conf`
- stock style stack in `defconf/qpe.conf` was Sharp-oriented (`Theme = ZBlue`, `Style = ZStyle`, `Decoration = ZDecoration`)

## Practical Import Notes

Safe to import now:

- icons
- wallpapers
- color schemes
- stock launcher chrome assets
- stock `qpe.conf` and `Launcher.conf` as presets/reference only

Not safe to assume directly runnable on our current userspace without rebuild/compat work:

- proprietary stock binaries such as `netfront3`, `movieplayer`, `musicplayer`, `filesearch`, `wlanmon`
- stock `qcop` and `sysinfo` binaries from original rootfs
- Sharp `ZStyle` / `ZDecoration` behavior as-is

## Added In This Workspace

`stage_cacko123_classic_pack.sh` stages the reusable stock visual bundle into current `opie-stage`:

- stock wallpapers
- stock launcher chrome images
- stock root icon aliases
- stock color schemes
- stock `zthemes` / `zstyles` saved under `etc/cacko123/`
- stock and default `qpe.conf` / `Launcher.conf` presets under `home/zaurus/Settings/cacko123-presets/`

`apply_cacko123_classic_preset.sh` applies a safe stock-like visual preset on top of current Opie:

- keeps Opie `Light` + `Default` decoration for ABI safety
- imports `ZBlue` palette values directly into `qpe.conf`
- switches launcher tabs to stock `wallpaper/cacko`
- keeps `Columns = 0` and reduces icon scale toward the classic Cacko density
- remaps matching system desktop icons to stock Cacko root icons
