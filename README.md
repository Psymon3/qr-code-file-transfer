# qr-code-file-transfer

Transfer a file from one device to another **using images only**: the file is encrypted, split into a series of QR codes shown on screen, then rebuilt by filming them with a phone or a webcam. No network, no cable, no USB stick.

> **100 % offline, by design.** Nothing in this project ever touches the network: the PowerShell script, the browser encoder page, the reconstruction page and the slideshow they generate run entirely on your own devices, and your file (encrypted or not) is never sent anywhere. See [Offline by design](#offline-by-design).

- **`file-to-qr-codes.ps1`**: 100 % native PowerShell script (Windows PowerShell 5.1 or PowerShell 7+), with no module, no DLL and no network call. The file is always encrypted with AES-256 before being split.
- **`file-to-qr-codes.sh`**: the same encoder for **Linux**, as a bash script (it should also run on macOS with Homebrew's `qrencode`, untested). Fully local, no network call: it only needs `python3` (standard library only) and `qrencode`, which it checks for at start-up. Same options, same output (see [Linux: file-to-qr-codes.sh](#linux-file-to-qr-codessh)).
- **`file-to-qr-codes.html`**: the same encoder as the script, as a standalone page that runs in any recent browser (Windows, macOS, Linux, phone), with no PowerShell needed. Same options, same output, all in the browser's memory. Branch `dev-full-html`: **https://psymon3.github.io/qr-code-file-transfer/dev-full-html/file-to-qr-codes.html** (see [Encoding in the browser](#encoding-in-the-browser-file-to-qr-codeshtml)).
- **`qr-codes-to-file.html`**: standalone page that reads the QR codes and rebuilds the file. It is online here: **https://psymon3.github.io/qr-code-file-transfer/qr-codes-to-file.html**
- Development version (branch `dev`), for testing changes before they reach `main`: **https://psymon3.github.io/qr-code-file-transfer/dev/qr-codes-to-file.html**
- `Reconstruction.html` only redirects to `qr-codes-to-file.html`, so old links and bookmarks keep working.
- **`FORMAT.md`**: full technical description (packet format, encryption, reconstruction algorithm).

## Tutorial

### 1. On the source computer: generate the QR codes

Download `file-to-qr-codes.ps1` (**Code → Download ZIP** button, or `git clone`), open PowerShell in its folder, then run:

```powershell
.\file-to-qr-codes.ps1 -Path C:\path\to\my-file.pdf
```

If Windows blocks the script from running:

```powershell
powershell -ExecutionPolicy Bypass -File .\file-to-qr-codes.ps1 -Path C:\path\to\my-file.pdf
```

The script asks for a **password** twice (masked input). Pick a long passphrase: it is what protects the file.

The result is written to `QR_Output\<name>_<ID>\` next to the script:

| File | Use |
|---|---|
| `<name>.html` | **QR code slideshow, to use for the transfer** |
| `<name>.gif` | The same slideshow as an animated GIF |
| `packet_0000.png`, … | One PNG per QR code |
| `packets.txt`, `manifest.json` | Text content of the QR codes and manifest, for debugging |

### 2. Show the slideshow

Open `<name>.html` in a browser on the source computer, preferably in full screen (**F** key).

| Key / control | Effect |
|---|---|
| Space | Pause / play |
| ← → (or ↑ ↓, Page Up / Down, `+` `-`) | Previous / next QR code, or page in the grid view |
| Home / End | First / last QR code or page |
| A number, then Enter | Go to that packet (slideshow) or that page (grid); Enter alone shows the next one |
| `.` or G | Switch between the slideshow and the grid view |
| `*` `/` | Grid view: larger / smaller QR codes (fewer / more per page) |
| F | Full screen |
| View | **Slideshow** (1, 2 or 4 QR codes that change automatically) or **Grid** (as many QR codes as fit the screen, page by page) |
| Delay | How long each QR code (or page) is shown |
| Per screen | Slideshow view: show 1, 2 or 4 QR codes at a time (2 to 4 times faster) |
| QR size | Grid view: −/+ change how many QR codes fit on a page |
| Packets | Replay only some QR codes, for example `3,7-9` |

**Grid view**: fills the screen with as many QR codes as fit while staying readable (at least 4 screen pixels per QR module by default, adjustable with **QR size** or `*` `/`), each with its packet number underneath. It starts paused: film a page with the phone until all of its codes are received, then go to the next page (`+`, Enter or →). The reconstruction page reads several QR codes in the same camera frame, so a whole page is captured at once.

Every key works with the numeric keypad, NumLock on (digits, `+` `-` `*` `/` `.` Enter) or off (arrows, Page Up / Down, Home / End, Ins = play / pause, Del = switch view).

### 3. On the destination device: rebuild the file

1. Open **https://psymon3.github.io/qr-code-file-transfer/qr-codes-to-file.html** on the phone (or open `qr-codes-to-file.html` locally on a PC with a webcam).
2. Tap **Start camera** and film the slideshow. The order does not matter, and a counter shows the progress.
3. If packets are missing, tap **copy** next to "Missing", then paste the list into the slideshow's **Packets** field to replay only those.
4. Once all packets are received, the page checks the size and the SHA-256 hash, then offers to:
   - **Decrypt** on the spot by entering the password, to get the original file directly;
   - or **download the encrypted `.zip`**, to open later with 7-Zip, WinRAR, PeaZip or ZArchiver (Android). Windows File Explorer cannot open this type of archive.

Progress is kept if the page is reloaded; **Reset** clears it. Without a camera, **Import images** accepts PNGs, screenshots or `packets.txt`.

The page contains no data and sends nothing over the network: everything happens in the browser. The HTTPS address is only there to allow camera access on phones.

### Linux: `file-to-qr-codes.sh`

On Linux, use the bash script instead of the PowerShell one. It produces exactly the same outputs (same QRF1 packets, same encrypted containers, same PNGs, GIF and HTML slideshow), read by `qr-codes-to-file.html` like the others.

**Requirements**, all local: `bash`, `python3` 3.6 or later (standard library only, no `pip` package) and `qrencode` 3.4 or later. The script checks for them at start-up and, if one is missing, prints the install command for your distribution, for example:

```bash
sudo apt install python3 qrencode        # Debian, Ubuntu, Mint
sudo dnf install python3 qrencode        # Fedora, RHEL
sudo pacman -S python qrencode           # Arch
sudo zypper install python3 qrencode     # openSUSE
sudo apk add python3 libqrencode-tools   # Alpine
```

Installing them is the only step that uses the network; running the script never does.

**Usage:**

```bash
chmod +x file-to-qr-codes.sh             # once
./file-to-qr-codes.sh ~/Documents/my-file.pdf
```

The script asks for the **password** twice (masked input), then writes `QR_Output/<name>_<ID>/` next to the script (or in the current folder if the script's folder is read-only), with the same files as the PowerShell script.

```bash
# Quick: only the animated GIF, written in the current folder
./file-to-qr-codes.sh --quick secret.txt

# Less dense QR codes, more error correction, HTML slideshow only
./file-to-qr-codes.sh -c 300 -e Q -f html photo.jpg

# Custom archive name: transfers perso-myarchive.zip, which contains secret.txt
./file-to-qr-codes.sh -n perso-myarchive.zip secret.txt

# Stronger encryption, 4 QR codes per screen
./file-to-qr-codes.sh --encryption gcm -p 4 -c 250 secret.txt

# Automated use: password read from a file (or "-" for standard input)
./file-to-qr-codes.sh --password-file ./pw.txt secret.txt
```

| Script option | PowerShell parameter |
|---|---|
| `-o`, `--output-dir DIR` | `-OutputDirectory` |
| `-c`, `--chunk-size N` | `-ChunkSize` |
| `-e`, `--error-correction L\|M\|Q\|H` | `-ErrorCorrection` |
| `-V`, `--qr-version N` | `-Version` |
| `-s`, `--module-size N` | `-ModuleSize` |
| `--gif-module-size N` | `-GifModuleSize` |
| `-b`, `--border N` | `-Border` |
| `-f`, `--format png,gif,html` | `-Format` |
| `-d`, `--frame-delay MS` | `-FrameDelayMs` |
| `--encryption zip\|gcm` | `-Encryption` |
| `--kdf-iterations N` | `-KdfIterations` |
| `-n`, `--output-name NAME` | `-OutputName` |
| `-p`, `--qr-per-screen 1\|2\|4` | `-QrPerScreen` |
| `-q`, `--quick` | `-Quick` |
| `--password-file FILE` | `-Password` |

Defaults are the same as the PowerShell script's; `./file-to-qr-codes.sh --help` lists them. With `--quick`, an existing GIF is never replaced (the ID is added to the name instead).

### Encoding in the browser (`file-to-qr-codes.html`)

Instead of the PowerShell script, open `file-to-qr-codes.html` (from the repository, saved on the device, or the online copy) in Chrome, Edge, Firefox or Safari:

1. Drop the file on the page (or tap to choose it).
2. Type the password twice.
3. Pick the options (the same as the script's parameters, see the table below), then **Generate the QR codes**.
4. **Present** shows the slideshow straight away, full screen, without saving anything (same controls as the HTML slideshow, grid view included). Or download what you need: the HTML slideshow, the GIF, the PNGs, `packets.txt`, `manifest.json`, everything as one `.zip`, or the encrypted archive itself.

| Page option | Script parameter |
|---|---|
| Encryption (Zip / Gcm) | `-Encryption` |
| Archive name | `-OutputName` |
| QR codes per screen | `-QrPerScreen` |
| Bytes per QR code | `-ChunkSize` |
| Delay per QR code | `-FrameDelayMs` |
| Quick: animated GIF only | `-Quick` |
| Advanced: error correction, QR version, PBKDF2 iterations | `-ErrorCorrection`, `-Version`, `-KdfIterations` |
| Advanced: module sizes, margin | `-ModuleSize`, `-GifModuleSize`, `-Border` |
| Advanced: outputs (PNG, GIF, HTML) | `-Format` |

The output follows the same format (QRF1, see [FORMAT.md](FORMAT.md)) and is read by `qr-codes-to-file.html` exactly like the script's. Nothing is written to disk until you click a download button, and the password fields are cleared once the archive is encrypted.

## Useful settings

```powershell
# Quick: only the animated GIF, written in the current folder
.\file-to-qr-codes.ps1 -Path .\secret.txt -Quick

# Less dense QR codes (easier to read), more error correction, HTML slideshow only
.\file-to-qr-codes.ps1 -Path .\photo.jpg -ChunkSize 300 -ErrorCorrection Q -Format Html

# Custom archive name: transfers perso-myarchive.zip, which contains secret.txt
.\file-to-qr-codes.ps1 -Path .\secret.txt -OutputName perso-myarchive.zip

# Stronger encryption, 4 QR codes per screen (smaller packets so they stay readable)
.\file-to-qr-codes.ps1 -Path .\secret.txt -Encryption Gcm -QrPerScreen 4 -ChunkSize 250
```

| Parameter | Default | Role |
|---|---|---|
| `-ChunkSize` | 500 | Bytes per QR code: smaller = easier to read but more QR codes |
| `-ErrorCorrection` | M | L, M, Q or H (7 / 15 / 25 / 30 % redundancy) |
| `-FrameDelayMs` | 800 | How long each QR code is shown |
| `-Format` | Png, Gif, Html | Outputs to produce |
| `-OutputDirectory` | `QR_Output\<name>_<ID>` | Output folder |
| `-OutputName` | `archive-<name>.zip` | Name of the transferred archive, e.g. `perso-myarchive.zip` |
| `-Encryption` | Zip | `Gcm` for the stronger AES-256-GCM mode (see Security) |
| `-QrPerScreen` | 1 | QR codes per screen in the slideshow and per GIF frame: 1, 2 or 4 |
| `-Quick` | off | Only writes the animated GIF, in the current folder: no `QR_Output` folder, PNG, HTML or text files. Never replaces an existing GIF (adds the ID instead) |

The full list is in [FORMAT.md](FORMAT.md). Rule of thumb: about 2 QR codes per KB with the default settings.

**Reading tips**: turn up the source screen's brightness, avoid reflections, and if the camera struggles, reduce `-ChunkSize` or lengthen the delay.

## Offline by design

This is one of the main reasons the project exists: the file goes from one screen to one camera, and **nothing is ever sent over the network**, at any step.

**The PowerShell script (`file-to-qr-codes.ps1`)**
- Uses only PowerShell and the .NET classes built into Windows: no module to install, no DLL, no `Add-Type`, no external tool.
- Makes no network call: no `Invoke-WebRequest`, `Invoke-RestMethod`, `WebClient`, `HttpClient`, socket or DNS lookup. There is not a single URL in the script.
- Encryption, QR encoding, PNG and GIF writing are all implemented in the script itself and run on your machine. The only files it writes are the outputs, in the folder you chose.

**The Linux script (`file-to-qr-codes.sh`)**
- Uses only `bash`, `python3` with its standard library (run in isolated mode, `python3 -I`, so no user package or local file can be loaded) and the `qrencode` command. No `curl`, `wget`, `pip` or any other download: there is not a single URL in the code that runs.
- AES-256 (checked against the FIPS-197 test vector at every start), the WinZip AES counter mode, AES-GCM, the ZIP container, the PNG writer and the animated GIF writer are implemented in the script; PBKDF2, HMAC, SHA-256, Deflate and the random salts come from Python's standard library (`hashlib`, `hmac`, `zlib`, `os.urandom`). `qrencode` is called locally, the packet text being passed on its standard input.
- The file is read into memory and encrypted there; the clear-text copy and the password bytes are overwritten once the archive is built (best effort: Python cannot guarantee that no other copy remains in memory). The only files written are the outputs.
- You can check it yourself by running it with networking turned off, for example `unshare -rn ./file-to-qr-codes.sh secret.txt` (an empty network namespace): it works the same.

**The browser encoder (`file-to-qr-codes.html`)**
- A single self-contained HTML file with no library at all: the QR encoder, the PNG and GIF writers and the WinZip AES counter mode are ported from the PowerShell script into inline JavaScript. Deflate uses the browser's built-in `CompressionStream`; PBKDF2, HMAC, AES-GCM, SHA-256 and the random salts use the built-in WebCrypto.
- Locked by the same strict Content-Security-Policy as the reconstruction page (`default-src 'none'; connect-src 'none'; worker-src 'none'; frame-src 'none'; form-action 'none'`, images limited to `data:` and `blob:`).
- The file is read into the tab's memory, encrypted there, and the clear-text copy and password bytes are wiped once the archive is built. Nothing is stored in the browser (no localStorage, no IndexedDB): closing the tab forgets everything. Downloads are generated locally as `blob:` URLs.

**The reconstruction page (`qr-codes-to-file.html`)**
- A single self-contained HTML file: all the JavaScript (QR decoder, decryption) and CSS are inline. No CDN, no external script, font, image or stylesheet.
- Locked by a strict Content-Security-Policy: `default-src 'none'; connect-src 'none'; worker-src 'none'; frame-src 'none'; form-action 'none'`, with images and video limited to local `data:`, `blob:` and the camera stream. Even if code tried, the browser would block any `fetch`, XHR, WebSocket, beacon or external request.
- Decryption uses the browser's built-in WebCrypto. The camera stream, the packets and the rebuilt file stay in the page; received packets are kept only in the browser's local storage (IndexedDB) so a reload doesn't lose progress, and **Reset** clears them.

**The generated slideshow (`<name>.html`)**
- Also self-contained (QR images embedded as `data:` URIs) and locked by the same kind of CSP (`default-src 'none'`), so it can't load or send anything either.

**About the online copy**
- https://psymon3.github.io/qr-code-file-transfer/qr-codes-to-file.html is plain static hosting on GitHub Pages: the page is downloaded once, like any web page, then works without the network. HTTPS is only there because phones allow the camera on secure pages.
- You don't have to use it: save `qr-codes-to-file.html` on the device (or open the copy from this repository) and it works the same way with the network turned off, in airplane mode.

**How it was checked**: the Linux script was run inside an empty network namespace (`unshare -n`, no network interface at all), in Zip and Gcm modes, with 1 and 4 QR codes per screen: its PNGs were imported into the reconstruction page, decrypted, and matched the original files byte for byte; its PNGs and GIF frames were also read with an independent QR reader (zbar), and its archives decrypted with independent libraries (pyzipper for the AES ZIP, `cryptography` for AES-GCM). Then the browser encoder was run in Chromium with every request logged (Zip and Gcm modes, 1, 2 and 4 QR codes per screen, quick GIF, error levels M, Q and H): it made no request at all. Its outputs (PNGs, GIF frames, `packets.txt`) were imported into the reconstruction page, decrypted, and matched the original files byte for byte; its ZIP archives also open with a standard AES ZIP reader, and its QR matrices are bit-identical to those of a reference encoder. The reconstruction page and a generated slideshow were opened in a browser with every request logged, while importing packets and decrypting a GCM transfer end to end. The only request was the page file itself (plus local `blob:` URLs for the imported images); the rebuilt file matched the original byte for byte.

## Security

- Default: ZIP AES-256 encryption (WinZip AE-2), key derived from the password with PBKDF2-HMAC-SHA1 (1000 iterations, mandated by the format): **use a long passphrase**. As with any encrypted ZIP archive, **the file name and its size remain visible**.
- `-Encryption Gcm`: AES-256-GCM with a key derived by PBKDF2-HMAC-SHA256 (600 000 iterations), and the file name is encrypted too. The resulting `.qrfe` file can only be decrypted by the reconstruction page.
- The scripts and the browser encoder never write the file in clear text to disk; the QR codes only contain the encrypted archive.
- The reconstruction page is locked by a Content-Security-Policy: it can neither load nor send anything over the network.

## License

MIT, see [LICENSE](LICENSE).
