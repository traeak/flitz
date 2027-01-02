# Trying flitz on a real desktop

`zig build test` needs no display and cannot tell how flitz behaves on a desktop. These steps are for that. Most needed are macOS, where
only some examples were started yet, and Wayland with GNOME or KDE, where only a small compositor was used. For Windows see [below](#tried-so-far).

Do part A everywhere, and then the part for the system. Something is wrong if it differs from "you should see", if a program ends by itself, or if it
prints an error. If time is short, steps 1 to 5 tell the most.

## Building

All of this needs Zig 0.17.1, and uses the SDL3 backend.

**Linux with Wayland**, with SDL 3.2 or newer and its development files:

    zig build -Dbackend=sdl3
    export SDL_VIDEODRIVER=wayland    # or else SDL may take X11
    zig-out/bin/hello

**Windows**, built on Linux and then copied. Get the SDL3-devel package for MinGW from the releases of SDL and unpack it. In its
`x86_64-w64-mingw32/lib` copy `libSDL3.dll.a` to `libSDL3.a`. Then:

    zig build -Dtarget=x86_64-windows-gnu -p ../flitz-windows \
        --search-prefix path/to/x86_64-w64-mingw32
    cp path/to/x86_64-w64-mingw32/bin/SDL3.dll ../flitz-windows/bin/

Copy `../flitz-windows/bin` to the other computer. Start the programs from a terminal, to see errors.

**macOS**, on the Mac itself, with Homebrew:

    brew install sdl3 pkgconf
    zig build
    zig-out/bin/hello

The names below are those of the programs in `bin`. `cube` is not built with the others, as it needs the headers of SDL 3. Add `cube` to the
same command for it, such as `zig build cube -Dbackend=sdl3`.

## A. Everywhere

| | Start | Do | You should see |
|---|---|---|---|
| 1 | `widgets` | Open all menus, also with the right mouse button and the arrow keys. Move the window to the right and lower edge of the screen and open them again. | Menus open at their widget, stay on the screen, and close with a click elsewhere and with Escape. |
| 2 | `widgets` | Type into the fields, with accents and other special characters of your keyboard. Copy text to another program and back. | The right characters. The text arrives in both directions. On macOS the keys for that are Cmd+C and Cmd+V. |
| 3 | `window` | Press all buttons, and also maximize and minimize it with the title bar. | The window does it, and the field says what it is now. The frame and the contents fit each other. |
| 4 | `metrics`, `scale` | Compare the size of the text with other programs. Press ctrl with plus, minus and 0 (ctrl on macOS, too). | Sharp text of about the same size. Everything grows and shrinks, and nothing is cut off. |
| 5 | `choosers` | Open and save a file, first as it is, then with "Files with the dialog of the system" checked. Also cancel. | First the chooser of flitz, then that of the system. The answer is the path that you chose. |
| 6 | `drop`, `moving` | Drag a file from the file manager onto the panel of `drop`. Look at the moving picture. | The path of the file and a preview. The picture moves evenly. |
| 7 | `dock` | Drag a tab to other sides, and then out of the window. Close that window. | The panel goes where the mark was. Outside it gets a window of its own (not with Wayland, see below). |
| 8 | `browser`, `viewer` | Scroll with the wheel and with a touchpad. In `viewer` hold ctrl meanwhile. | It scrolls the usual way round and evenly. The picture zooms, and what is at the mouse stays there. |
| 9 | `keys` | Click the panel. Press letters, F keys, arrows, the keypad and combinations. | The right name for each. |
| 10 | `gpu` | Move the sliders, check "Pulse", and change the size of the window. | A colored area that follows, and not "Nothing to draw with here". |
| 11 | `cube` | Drag the cube with the left button, and press and release the right one meanwhile. Change the size of the window. | It spins evenly, follows the mouse until the left button is released, and is not stretched. Not "No graphics card", except on Windows without Vulkan. |

## B. Wayland

Say which desktop it is, and its version.

| | Start | Do | You should see |
|---|---|---|---|
| B1 | `pointer` | Move the mouse. | "not known". If there are numbers it runs with X11, so set `SDL_VIDEODRIVER` as above. |
| B2 | `editor` | Move the window with its title bar, and change its size at the edges. | A title bar, also on GNOME, where programs have to bring their own. |
| B3 | `widgets` | Set the scale of the screen to 125 % or 150 % and start it again. | The right size. It may be slightly soft. |
| B4 | `monitors` | With two monitors: move the window to the other one, best with another scale. | The map is right, and the text has the right size on both. |
| B5 | `widgets` | Type Chinese or Japanese with an input method, if there is one. | The text appears underlined while you type, and the list is beside it. |

## C. Windows

| | Start | Do | You should see |
|---|---|---|---|
| C1 | `widgets` | Set the scale of the screen to 150 % and start it again. | Sharp text, and not a stretched picture. |
| C2 | `widgets` | Press the Windows key with the period and choose an emoji. Type with an input method, if there is one. | The emoji in color, and the text where the cursor is. |
| C3 | `editor` | Drag the edge of the window for some seconds. | The contents follow while you drag, not only at the end. |
| C4 | `window` | Press the Windows key with the arrows. | The window goes to the sides, and the contents fit. |
| C5 | `settings` | Type a name, close it, and start it again. | The name is still there. |
| C6 | `monitors` | With two monitors of different scales: move the window to the other one. | It gets the right size there. |

## D. macOS

| | Start | Do | You should see |
|---|---|---|---|
| D1 | `hello`, `widgets` | Start them from a terminal, and look at them on a Retina screen. | They are in front of the terminal. Sharp text. |
| D2 | `editor` | Cmd+C, Cmd+V, Cmd+X, Cmd+A. Characters with Option, such as Option+e and then e. | They work as in other programs, and give é. |
| D3 | `widgets` | Press Ctrl+Cmd+Space and choose an emoji. | The emoji in color. |
| D4 | `window` | The green button, and "Full screen". | It fills the screen and comes back. |
| D5 | `editor` | Drag the edge of the window for some seconds. | The contents follow while you drag, not only at the end. |
| D6 | `settings` | Type a name, close it, and start it again. | The name is still there. |

## Tried so far

**Windows 11 Enterprise 26H2** in a virtual machine (QEMU, without a real graphics card), with SDL 3.4.22, on 2026-12-31. Steps 1 to 10 of
part A and all of part C were done, with two monitors at 100 % and 150 %, a Japanese input method and the US international keyboard. What was wrong is corrected: characters of
AltGr were not typed, windows did not get the right size on a monitor with another scale, and Japanese text was bold. Still to do there:

- Touchpads in step 8, and pens.
- How evenly the picture in step 6 moves. In the virtual machine it had the right speed, but was not quite even.
- Everything with a real graphics card, and step 11.

**Linux** with a real display, on 2027-01-01: only `cube`, which worked with the SDL3 backend and with the one for X11 (`zig build run-cube`).

## Already known

These do not have to be reported:

- With SDL 3 nothing can be dragged from flitz to other programs.
- With Wayland tabs and rows can only be dragged within one window. A tab gets a window of its own only while there is no other one, and the system
  decides where that is.
- With Wayland the place of the mouse is not known, and "To the middle" in `pointer` does nothing.
- With Wayland a click on the empty desktop may leave a menu open, and menus that are taller than the screen cannot be scrolled.
- On Windows and macOS, clocks and moving pictures stand still while a window is dragged or its size is changed.
- There is no menu bar at the top of the screen on macOS. Menus are in the window.
- flitz has no sound.

## What to send back

    System and version:
    Desktop (Linux), and graphics card if step 10 or 11 fails:
    Version of SDL:
    flitz (git rev-parse --short HEAD):
    Scale of the screen:
    Fine:             1 2 3 ...
    Wrong:            number, what happened, and what the terminal said
    Not tried:

A picture of the whole screen helps with everything that looks wrong.
