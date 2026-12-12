# qr-code-file-transfer

Transfer a file from one device to another **using images only**: the file is encrypted, split into a series of QR codes shown on screen, then rebuilt by filming them with a phone or a webcam. No network, no cable, no USB stick.

> **100 % offline, by design.** Nothing in this project ever touches the network: the PowerShell script, the reconstruction page and the slideshow it generates run entirely on your own devices, and your file (encrypted or not) is never sent anywhere. See [Offline by design](#offline-by-design).

- **`file-to-qr-codes.ps1`**: 100 % native PowerShell script (Windows PowerShell 5.1 or PowerShell 7+), with no module, no DLL and no network call. The file is always encrypted with AES-256 before being split.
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

**The reconstruction page (`qr-codes-to-file.html`)**
- A single self-contained HTML file: all the JavaScript (QR decoder, decryption) and CSS are inline. No CDN, no external script, font, image or stylesheet.
- Locked by a strict Content-Security-Policy: `default-src 'none'; connect-src 'none'; worker-src 'none'; frame-src 'none'; form-action 'none'`, with images and video limited to local `data:`, `blob:` and the camera stream. Even if code tried, the browser would block any `fetch`, XHR, WebSocket, beacon or external request.
- Decryption uses the browser's built-in WebCrypto. The camera stream, the packets and the rebuilt file stay in the page; received packets are kept only in the browser's local storage (IndexedDB) so a reload doesn't lose progress, and **Reset** clears them.

**The generated slideshow (`<name>.html`)**
- Also self-contained (QR images embedded as `data:` URIs) and locked by the same kind of CSP (`default-src 'none'`), so it can't load or send anything either.

**About the online copy**
- https://psymon3.github.io/qr-code-file-transfer/qr-codes-to-file.html is plain static hosting on GitHub Pages: the page is downloaded once, like any web page, then works without the network. HTTPS is only there because phones allow the camera on secure pages.
- You don't have to use it: save `qr-codes-to-file.html` on the device (or open the copy from this repository) and it works the same way with the network turned off, in airplane mode.

**How it was checked**: the page and a generated slideshow were opened in a browser with every request logged, while importing packets and decrypting a GCM transfer end to end. The only request was the page file itself (plus local `blob:` URLs for the imported images); the rebuilt file matched the original byte for byte.

## Security

- Default: ZIP AES-256 encryption (WinZip AE-2), key derived from the password with PBKDF2-HMAC-SHA1 (1000 iterations, mandated by the format): **use a long passphrase**. As with any encrypted ZIP archive, **the file name and its size remain visible**.
- `-Encryption Gcm`: AES-256-GCM with a key derived by PBKDF2-HMAC-SHA256 (600 000 iterations), and the file name is encrypted too. The resulting `.qrfe` file can only be decrypted by the reconstruction page.
- The script never writes the file in clear text to disk; the QR codes only contain the encrypted archive.
- The reconstruction page is locked by a Content-Security-Policy: it can neither load nor send anything over the network.

## License

MIT, see [LICENSE](LICENSE).
