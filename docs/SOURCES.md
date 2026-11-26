# Where the pictures come from

The three pictures in the README are screens of the QEMU guest. Nothing in them was typed or drawn afterwards.

## How a picture is made

`docs/capture.sh 6.18.65` boots one scenario on a kernel of the flavour `screen`. That flavour adds a graphical console (vesafb) with the Terminus 16x32 font that ships with the kernel. The screen is 3840x2160 pixels, which gives 240 columns and 67 rows.

Before the tests start, `lab/guest/init` sets two entries of the Linux console palette with the escape sequence `ESC ] P` and clears the screen. The colours are those of csintresearch.org.

| Theme | Background | Text |
|---|---|---|
| light | `#f7f5f0` | `#18181b` |
| dark | `#121315` | `#ece9e2` |

When the scenario has reached its end, the QMP command `screendump` makes QEMU write the framebuffer to a PNG file. Those full screens are in `docs/img/full/`. The last 16 pixel rows of a full screen are black, because 2160 is not a multiple of the 32 pixel row height and the console leaves the remainder unused.

`docs/crop.py` then cuts a rectangle of whole character cells out of the full screen and pastes it, unchanged, onto a canvas of the same background colour that is 40 pixels larger on every side. A one pixel frame goes around the canvas, `#dcd7cc` in the light picture and `#2f3034` in the dark one. The padding and the frame are the only pixels that do not come from the capture.

The light and the dark picture of a pair are two boots. Addresses, time stamps and counts therefore differ between them.

## The pictures

All captures were taken on 26 November 2026 with QEMU 10.2.1 (Debian package `1:10.2.1+ds-1ubuntu3.3`), software emulation (TCG), two virtual CPUs. The guest kernel is Linux 6.18.65 built with gcc 15.2.0.

| Picture | Size | Scenario | Kernel flavour | Cut from the full screen |
|---|---|---|---|---|
| `oops-light.png`, `oops-dark.png` | 1936 x 560 | `stale-file`, step 05, booted with `oops=panic` | `screen` | rows 0 to 14, columns 0 to 115 |
| `kaslr-light.png`, `kaslr-dark.png` | 1936 x 944 | `default`, only step 04 | `screen` | rows 0 to 26, columns 0 to 115 |
| `kcsan-light.png`, `kcsan-dark.png` | 1936 x 1008 | `race`, step 06 | `kcsan+screen` | rows 0 to 28, columns 0 to 115 |

In the dark KCSAN capture the kernel printed further reports after the first one. The cut ends with the first report in both themes.

## Hashes

SHA-256 of the files in this repository.

| File | SHA-256 |
|---|---|
| `docs/img/oops-light.png` | `2bb8cd44960506490bcc1399833e3b3b1424130263308dfedf81ed66b9ce2201` |
| `docs/img/oops-dark.png` | `5fe025ca5bbbf11fafa90df2c6b732b8ade093be53b0934c62667988eea6a8f0` |
| `docs/img/kaslr-light.png` | `c3bee60899841b9e33f598553effdafcdaa3195ee8e8429953ac3e7cdc38da4f` |
| `docs/img/kaslr-dark.png` | `2ead5ef7a99607d1105f5bed3e0ab0bb096197bac52b5dae67762e0dc33b5a47` |
| `docs/img/kcsan-light.png` | `ef7ef403da7493892d377b0cb0832983c541f44b1b8e8f91be12f2bf2cf0422d` |
| `docs/img/kcsan-dark.png` | `71c8b66abd5f8a47878aa10efb19dc0aeb2c974aa18f20896db7eddf702e846c` |
| `docs/img/full/oops-light.png` | `406a29a4e4327d81a857d29b246d8e98c1c4f56598925e2141e2432ad6d12548` |
| `docs/img/full/oops-dark.png` | `58d00015754eb8426c15448618792c7417a3875673c8d8dd85f6ef9111267755` |
| `docs/img/full/kaslr-light.png` | `d5f1160bb009855b3c6eb27c901cee94ab0bf331d4bfcb1865182f8881c818e7` |
| `docs/img/full/kaslr-dark.png` | `39d1fe147cd81980372f0ff786c08a84e25a5ad60db2f3fd27161583ea7bfd23` |
| `docs/img/full/kcsan-light.png` | `6640ca69061afdbb194dc6f2310b94ee9d2051c293b23b24437fd61c733dce00` |
| `docs/img/full/kcsan-dark.png` | `462d3a521c95b92ac2705cfcc2d525098e9897a24a533980f3b4c07db281b075` |

## Make them again

```sh
bash lab/kernel.sh 6.18.65 screen
bash lab/kernel.sh 6.18.65 kcsan+screen
bash docs/capture.sh 6.18.65                           # full screens into .cache/screens/6.18.65/
python3 docs/crop.py .cache/screens/6.18.65 docs/img   # needs the Pillow package
```

A new capture is a new boot, so its numbers and its hashes will differ from the ones above.
