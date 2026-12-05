# Xbox Series X/S Controller Mapping for REV Driver Hub

This tool helps a wired Xbox Series X/S controller work with the REV Driver
Hub. It copies a matching Android controller layout onto the Driver Hub. This
is **unofficial and unsupported**; use it at your own risk and ask a mentor to
check current FIRST rules.

## Before You Start

- Ask a mentor to help. Keep the robot disabled while setting this up and
  testing the controller.
- Turn on the REV Driver Hub (the Driver Station).
- Use a USB **data** cable to connect the Driver Hub's **USB-C port** to your
  Windows computer. A charge-only cable will not work.
- Plug the wired Xbox Series X/S controller into a USB-A port on the Driver
  Hub.
- The Driver Hub must have a debug-enabled operating system that allows ADB
  root. The installer will stop if its safety checks fail.

## Turn On USB Debugging

1. On the Driver Hub, open the Android **Settings** app.
2. Find **Developer options**, often under **System**. If it is missing, open
   **About device** or **About phone**, find **Build number**, and tap it
   seven times. Go back to Settings and open **Developer options**. Menu names
   can vary by version.
3. Turn on **Developer options**, then turn on **USB debugging**.
4. If the Driver Hub asks whether to allow USB debugging for this computer,
   tap **Allow** only if you trust this computer.

The tool does not turn USB debugging on or off for you.

## Start the Tool

1. Download all four tool files into the same folder:
   `Start-Mapping.cmd`, `REV-DS-XboxX-Mapping.ps1`,
   `Fix-Xbox-DriverHub.ps1`, and `Test-Status.ps1`. The app needs the launcher
   and the two app scripts; `Test-Status.ps1` is an optional hardware-free
   check. If you downloaded a ZIP, extract it first and keep all four files
   together.
2. Double-click `Start-Mapping.cmd`.
3. The app checks whether ADB is installed and whether an authorized Driver
   Hub is connected by USB. If it cannot find ADB, click **Locate ADB** and
   choose `adb.exe` inside the Android SDK `platform-tools` folder.
4. If you do not have ADB, click **Get Android Studio** and ask a mentor for
   help installing Android SDK Platform Tools with Android Studio's
   **SDK Manager**. You can also install [Android SDK Platform
   Tools](https://developer.android.com/tools/releases/platform-tools)
   directly. Click **Refresh** after installation.
5. When the right Driver Hub is detected, check the mapping status and click
   **Copy Mapping**.
6. Read the PowerShell window. Type `YES` and press Enter only if you want to
   continue. The Driver Hub may briefly disconnect; follow any reconnect
   prompts and wait for it to reboot.

Android Studio is offered through `winget` when available. Otherwise, the app
opens the [official Android Studio download page](https://developer.android.com/studio).
After installing Android Studio, you may still need to install Android SDK
Platform Tools in **SDK Manager**.

## Check the Controller

After the Driver Hub restarts, keep the robot disabled:

1. In Driver Station, remove any conflicting **Gamepad Type Override**.
2. Press **Start + A** on the controller to bind it.
3. Open **Utility Modes > Test Gamepad** and check both sticks, triggers, and
   buttons before driving. Menu names can vary by version.
4. When finished, go back to Driver Hub **Settings > Developer options** and
   turn **USB debugging** off.

## Safety and Troubleshooting

- The installer checks that the connected device is a REV Driver Hub, checks
  that its OS permits ADB root, and verifies the built-in Xbox layout before
  making changes. It does not flash, reset, or modify the Control Hub.
- It will not overwrite a different mapping file. If the GUI says a mapping
  already exists but differs, stop and ask a mentor; do not delete or replace
  it casually.
- If no Driver Hub is detected, check that the cable supports data, the
  Driver Hub is connected through its USB-C port, USB debugging is enabled,
  and you approved the computer on the Driver Hub. Click **Refresh**.
- If mapping status is unknown, the Driver Hub may not let ADB read that
  location. Ask a mentor rather than guessing.
- If Windows or PowerShell blocks the app, stop and ask a mentor for help.
- Installing the mapping reboots the Driver Hub. Android or REV updates may
  change or remove it. A factory reset or reflash also removes it.

### Remove the Mapping

Only remove the mapping if a mentor confirms it is the right action. Connect
only the intended Driver Hub. Replace `SERIAL` with its ADB serial. Check that
the connected device is the Driver Hub before continuing:

```powershell
adb -s SERIAL shell getprop ro.product.model
```

Continue only if the result is `Driver Hub`. Then request ADB root. The hub
may briefly disconnect; wait for it to reconnect:

```powershell
adb -s SERIAL root
adb -s SERIAL shell id
```

Continue only if the result includes `uid=0(root)`. Then remove **only** the
Xbox-specific file and reboot:

```powershell
adb -s SERIAL shell rm /data/system/devices/keylayout/Vendor_045e_Product_0b12.kl
adb -s SERIAL reboot
```

Do not remove any other key layout.
