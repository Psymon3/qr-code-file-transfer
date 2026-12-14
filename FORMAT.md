# file-to-qr-codes.ps1: file → series of QR codes

The script always asks for a password and always encrypts the file (see "Encryption").

100 % native PowerShell script (Windows PowerShell 5.1 or PowerShell 7+). No module, no DLL, no network call: the QR encoder (Reed-Solomon, masks, versions 1 to 40), the PNG writer and the animated GIF writer are coded in the script.

Linux equivalent: `file-to-qr-codes.sh` (bash + `python3` standard library + `qrencode`, all local, no network call) produces the same outputs, with GNU-style options mapped one to one on the parameters below (`-c`/`--chunk-size` for `-ChunkSize`, etc., see `./file-to-qr-codes.sh --help` and the README, section "Linux").

Browser equivalent: `file-to-qr-codes.html` produces exactly the same outputs (same packet format, same containers, same slideshow), with the same options as the parameters below, entirely in the browser's memory. See the README, section "Encoding in the browser".

## Usage

```powershell
# Asks for the password, then produces PNG + animated GIF + HTML slideshow in .\QR_Output\<name>_<ID>\
.\file-to-qr-codes.ps1 -Path .\secret.txt

# Less dense QR codes (easier to read), more error correction, HTML only
.\file-to-qr-codes.ps1 -Path C:\temp\photo.jpg -ChunkSize 300 -ErrorCorrection Q -Format Html
```

If running scripts is blocked: `powershell -ExecutionPolicy Bypass -File .\file-to-qr-codes.ps1 -Path .\secret.txt`

| Parameter | Default | Role |
|---|---|---|
| `-Path` | (required) | File to convert |
| `-OutputDirectory` | `QR_Output\<name>_<ID>` next to the script | Output folder |
| `-ChunkSize` | 500 | Data bytes per QR code (smaller = less dense QR codes, but more of them) |
| `-ErrorCorrection` | M | L, M, Q or H (7 / 15 / 25 / 30 % redundancy) |
| `-Version` | 0 (auto) | Forces QR version 1 to 40 |
| `-ModuleSize` | 8 | Pixels per module in the PNGs and the HTML |
| `-GifModuleSize` | 4 | Pixels per module in the GIF |
| `-Border` | 4 | White margin, in modules |
| `-Format` | Png, Gif, Html | Outputs to produce |
| `-FrameDelayMs` | 800 | How long each QR code is shown (GIF and HTML) |
| `-Password` | (prompted on the keyboard) | Optional: password as a `SecureString`, for automated use |
| `-Encryption` | Zip | `Zip` (AES-256 ZIP, opens with 7-Zip) or `Gcm` (AES-256-GCM, stronger, decrypted by the reconstruction page only) |
| `-KdfIterations` | 600000 | PBKDF2-SHA256 iterations for `-Encryption Gcm` |
| `-OutputName` | `archive-<name>.zip` | Name of the transferred archive, e.g. `perso-myarchive.zip` (it still contains `secret.txt`) |
| `-QrPerScreen` | 1 | QR codes shown at the same time in the HTML slideshow and in each GIF frame: 1, 2 or 4 |
| `-Quick` | off | Only writes the animated GIF, in the current folder: no `QR_Output` folder, PNG, HTML or text files. Never replaces an existing GIF (adds the ID instead) |

## Encryption (always on)

Two modes, chosen with `-Encryption`:

| | `Zip` (default) | `Gcm` |
|---|---|---|
| Container | AES-256 ZIP archive (WinZip AE-2), `.zip` | QRFE container, `.qrfe` |
| Key derivation | PBKDF2-HMAC-SHA1, 1000 iterations (fixed by the format) | PBKDF2-HMAC-SHA256, 600 000 iterations |
| Encryption / integrity | AES-256-CTR + HMAC-SHA1 | AES-256-GCM (authenticated) |
| File name | visible in the archive headers | encrypted |
| Opens with | the reconstruction page, 7-Zip, WinRAR, PeaZip, ZArchiver | the reconstruction page only |

### `Zip` mode

The password is asked twice, with masked input. The file is placed in a ZIP archive encrypted with **AES-256**, in the standard WinZip AE-2 format. It can be opened with 7-Zip, WinRAR, PeaZip, or ZArchiver on Android. Windows File Explorer, however, cannot open this type of archive.

The archive is built **entirely in memory**: the file is never written in clear text to disk, and the clear-text copy is wiped from the script's memory after encryption. The QR codes, the GIF, the HTML, `packets.txt` and `manifest.json` only contain the encrypted archive.

The format imposes the following choices:
- **Keys.** They are derived from the password with PBKDF2-HMAC-SHA1, 1000 iterations and a random 16-byte salt. The iteration count is fixed by the format, so **a long password** (a passphrase) is essential.
- **Encryption.** AES-256 in CTR mode.
- **Integrity.** An HMAC-SHA1 code detects any tampering or a wrong password.
- **What stays visible.** As with any encrypted ZIP archive, the **file name** and its **original size** appear in clear text in the archive headers. The content itself is encrypted.

The manifest (packet 0) describes the archive: `name` = `archive-<name without extension>.zip` (e.g. `archive-secret.zip`, which contains `secret.txt`), or the `-OutputName` value, and `size`/`sha256` are those of the encrypted archive. It also adds `"container":"zip-aes256"`.

### `Gcm` mode (stronger)

The 600 000 PBKDF2-SHA256 iterations make each password guess about 600 times more expensive than in `Zip` mode, and the original file name is encrypted with the content. The page decrypts with the browser's WebCrypto (so it must be served over HTTPS, or opened as a local file). Under PowerShell 7 the script uses .NET's `AesGcm`; under Windows PowerShell 5.1, which lacks it, GCM is computed by the script itself (AES-ECB counter mode + table-driven GHASH). PBKDF2-SHA256 needs .NET Framework 4.7.2 or later on 5.1.

Container (`.qrfe`), all integers big-endian:

```
"QRFE" | version (1 byte, = 1) | iterations (uint32) | salt (16) | nonce (12) | ciphertext | GCM tag (16)
```

- Key = PBKDF2-HMAC-SHA256(password UTF-8, salt, iterations, 32 bytes).
- The first 37 bytes (magic to nonce) are the GCM additional authenticated data: changing the iteration count or the salt makes decryption fail.
- Plaintext = name length (uint16) | name (UTF-8) | method (1 byte: 0 = stored, 8 = raw Deflate) | data.

The manifest has `"container":"aes256-gcm"` and `name` = `archive-<name>.qrfe` (or the `-OutputName` value). A downloaded `.qrfe` can be decrypted later by importing it in the reconstruction page.

### Archive name (`-OutputName`)

`-OutputName perso-myarchive.zip` replaces `archive-<name>.zip`: the transferred file is `perso-myarchive.zip`, and it still contains `secret.txt`. The extension (`.zip` or `.qrfe`) is added if it is missing. The output folder (`QR_Output\perso-myarchive_<ID>`), the HTML and the GIF are named after it, so the original name appears in none of the outputs, except inside the ZIP headers in `Zip` mode.

### What is produced

- `packet_0000.png`, `packet_0001.png`, …: one QR code per packet.
- `<name>.gif`: animated GIF that loops over all packets (2 or 4 per frame, in a grid, with `-QrPerScreen`).
- `<name>.html`: standalone slideshow, recommended for the transfer. You can show 1, 2 or 4 QR codes at a time ("Per screen"), set the delay, pause (Space), go forward or back (arrows), switch to full screen (F), and replay only some packets (e.g. `0,3,7-9`) to fill in the missing ones. With 2 or 4 per screen, each QR code is smaller: use `-ChunkSize 250` or so to keep them readable. A **Grid** view (`.` or G key) instead fills the screen with as many QR codes as stay readable (at least 4 screen pixels per module, adjustable with `*` `/`), page by page: `+` `-` or the arrows change page, a number then Enter goes to a page. Every key also works on the numeric keypad.
- `packets.txt`: the exact text of each QR code, one per line. Handy for developing the reconstruction app without scanning.
- `manifest.json`: the manifest in clear text.

## Packet format (QRF1)

Each QR code contains one line of text:

```
QRF1:<ID>:<INDEX>:<TOTAL>:<CRC32>:<DATA>
```

| Field | Content |
|---|---|
| `QRF1` | Format signature and version |
| `ID` | 8 uppercase hexadecimal characters: the first 4 bytes of the SHA-256 of the encrypted archive. They identify the series, which makes it possible to ignore QR codes from another file. |
| `INDEX` | Packet number, in decimal, from `0` to `TOTAL-1` |
| `TOTAL` | Total number of packets in the series, manifest included |
| `CRC32` | CRC-32 (IEEE, the zip/PNG one) of the decoded bytes of `DATA`, 8 uppercase hex |
| `DATA` | Packet bytes encoded in **Base45** (RFC 9285) |

To split the fields, cut the line on the **first 5** `:` only, because the Base45 alphabet itself contains `:`.

Why Base45: all its characters (`0-9 A-Z space $ % * + - . / :`) belong to the QR code alphanumeric mode, the most compact one for text (~97 % efficiency versus 75 % for Base64). And the content stays plain text, which every QR reader (ZXing, ML Kit, Vision…) returns unaltered, unlike raw binary bytes.

### Packet 0: the manifest

Decoded `DATA` = UTF-8 JSON, for example:

```json
{"format":"QRF1","name":"archive-secret.zip","size":172,"sha256":"2ebe…1559","encoding":"none","payload":172,"chunk":500,"packets":2,"container":"zip-aes256"}
```

| Key | Meaning |
|---|---|
| `name` | Name of the transferred archive (`archive-<name without extension>.zip`) |
| `size` | Size of the encrypted archive, in bytes |
| `sha256` | SHA-256 of the encrypted archive, in lowercase hex |
| `encoding` | `none`: the ZIP archive is already compressed before encryption. The value `gzip` is reserved for older unencrypted series. |
| `container` | `zip-aes256`: the payload is an AES-256 encrypted ZIP archive |
| `payload` | Size of the transferred payload (after any compression) |
| `chunk` | Maximum data size of a packet |
| `packets` | Equal to `TOTAL` |

### Packets 1 to TOTAL-1: the data

Packet `i` contains bytes `[(i-1)*chunk, i*chunk)` of the payload. The last one may be shorter.

## Reconstruction page: `qr-codes-to-file.html`

It is a standalone, single-file HTML page, with no library and no network access.

1. Open the page, tap **Start camera** and film the `<name>.html` slideshow. The order does not matter, and a counter shows the progress.
2. If packets are missing, "copy" next to "Missing" gives a list such as `3,7-9`, to paste into the slideshow's "Packets" field.
3. When everything is received, the page checks the size and the SHA-256, then offers the download.
4. For an encrypted archive, there are two options:
   - **download the encrypted `.zip`**, to open later with a ZIP app (or the `.qrfe`, to import in the page later);
   - **decrypt on the spot** by entering the password. A wrong password is reported and nothing is produced.

Other points:
- **Decoder.** The page uses the browser's native QR detector. If there is none (Chrome on Windows, Firefox, Safari…), a built-in decoder takes over without any visible change. Both read every QR code in the frame, so a slideshow with 2 or 4 QR codes per screen goes 2 or 4 times faster.
- **Resume.** Progress is kept in IndexedDB if the page is reloaded (no size limit in practice; progress saved by older versions in localStorage is moved over automatically). "Reset" clears it.
- **Without a camera.** "Import images" accepts PNGs, screenshots (several QR codes per image are fine), `packets.txt`, or a `.qrfe` file to decrypt.
- **No network.** A Content-Security-Policy forbids the page from loading or sending anything (`connect-src 'none'`, no external script, image or form). The password and the file never leave the browser.

**Camera access.** Browsers only allow it on a "secure" page:
- On a PC (webcam), opening the file directly in Chrome, Edge or Firefox is enough.
- On a phone, the page must be served over HTTPS. Any static hosting will do: the page contains no data.

## Reconstruction: algorithm (for another app)

1. Scan continuously. For each text read that starts with `QRF1:`, split on the first 5 `:`.
2. Decode `DATA` from Base45 and check the CRC-32 (reject the packet otherwise).
3. Store the packet by `ID` then `INDEX`, ignoring duplicates. Show the progress `received / TOTAL`, and the list of missing indexes to replay in the HTML.
4. Once all `TOTAL` packets are received: concatenate packets 1 to TOTAL-1 in order, GZip-decompress if `encoding = gzip`, then check the size and the SHA-256 from the manifest.
5. Save the file as `name`.

Base45 decoding: read the text in groups of 3 characters `c d e`, with `n = c + d×45 + e×2025` (values in the alphabet `0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:`), which gives 2 bytes `n >> 8` then `n & 0xFF`. A final group of 2 characters `c d` gives 1 byte `c + d×45`.

## Orders of magnitude

With the default settings (500 bytes per packet, level M), you get version 18 QR codes (89×89 modules), i.e. about 2 packets per KB of payload. Under PowerShell 7, a 40 KB file gives 81 QR codes in about 10 seconds, GIF included. Windows PowerShell 5.1 is slower, expect a few times longer.
