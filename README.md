# qr-code-file-transfer

Transfer a file from one device to another **using images only**: the file is encrypted, split into a series of QR codes shown on screen, then rebuilt by filming them with a phone or a webcam. No network, no cable, no USB stick.

> **100 % offline, by design.** Nothing in this project ever touches the network: the PowerShell script, the browser encoder page, the reconstruction page and the slideshow they generate run entirely on your own devices, and your file (encrypted or not) is never sent anywhere. See [Offline by design](#offline-by-design).

- **`file-to-qr-codes.ps1`**: 100 % native PowerShell script (Windows PowerShell 5.1 or PowerShell 7+), with no module, no DLL and no network call. The file is always encrypted with AES-256 before being split.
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
| ← → | Previous / next QR code |
| F | Full screen |
| Delay | How long each QR code is shown |
| Per screen | Show 1, 2 or 4 QR codes at a time (2 to 4 times faster) |
| Packets | Replay only some QR codes, for example `3,7-9` |

### 3. On the destination device: rebuild the file

1. Open **https://psymon3.github.io/qr-code-file-transfer/qr-codes-to-file.html** on the phone (or open `qr-codes-to-file.html` locally on a PC with a webcam).
2. Tap **Start camera** and film the slideshow. The order does not matter, and a counter shows the progress.
3. If packets are missing, tap **copy** next to "Missing", then paste the list into the slideshow's **Packets** field to replay only those.
4. Once all packets are received, the page checks the size and the SHA-256 hash, then offers to:
   - **Decrypt** on the spot by entering the password, to get the original file directly;
   - or **download the encrypted `.zip`**, to open later with 7-Zip, WinRAR, PeaZip or ZArchiver (Android). Windows File Explorer cannot open this type of archive.

Progress is kept if the page is reloaded; **Reset** clears it. Without a camera, **Import images** accepts PNGs, screenshots or `packets.txt`.

The page contains no data and sends nothing over the network: everything happens in the browser. The HTTPS address is only there to allow camera access on phones.

### Encoding in the browser (`file-to-qr-codes.html`)

Instead of the PowerShell script, open `file-to-qr-codes.html` (from the repository, saved on the device, or the online copy) in Chrome, Edge, Firefox or Safari:

1. Drop the file on the page (or tap to choose it).
2. Type the password twice.
3. Pick the options (the same as the script's parameters, see the table below), then **Generate the QR codes**.
4. **Present** shows the slideshow straight away, full screen, without saving anything. Or download what you need: the HTML slideshow, the GIF, the PNGs, `packets.txt`, `manifest.json`, everything as one `.zip`, or the encrypted archive itself.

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

**How it was checked**: the browser encoder was run in Chromium with every request logged (Zip and Gcm modes, 1, 2 and 4 QR codes per screen, quick GIF, error levels M, Q and H): it made no request at all. Its outputs (PNGs, GIF frames, `packets.txt`) were imported into the reconstruction page, decrypted, and matched the original files byte for byte; its ZIP archives also open with a standard AES ZIP reader, and its QR matrices are bit-identical to those of a reference encoder. The reconstruction page and a generated slideshow were opened in a browser with every request logged, while importing packets and decrypting a GCM transfer end to end. The only request was the page file itself (plus local `blob:` URLs for the imported images); the rebuilt file matched the original byte for byte.

## Security

- Default: ZIP AES-256 encryption (WinZip AE-2), key derived from the password with PBKDF2-HMAC-SHA1 (1000 iterations, mandated by the format): **use a long passphrase**. As with any encrypted ZIP archive, **the file name and its size remain visible**.
- `-Encryption Gcm`: AES-256-GCM with a key derived by PBKDF2-HMAC-SHA256 (600 000 iterations), and the file name is encrypted too. The resulting `.qrfe` file can only be decrypted by the reconstruction page.
- The script and the browser encoder never write the file in clear text to disk; the QR codes only contain the encrypted archive.
- The reconstruction page is locked by a Content-Security-Policy: it can neither load nor send anything over the network.

## License

MIT, see [LICENSE](LICENSE).
