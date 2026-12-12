# ConvertTo-QRCodes.ps1: file → series of QR codes

The script always asks for a password and always encrypts the file (see "Encryption").

100 % native PowerShell script (Windows PowerShell 5.1 or PowerShell 7+). No module, no DLL, no network call: the QR encoder (Reed-Solomon, masks, versions 1 to 40), the PNG writer and the animated GIF writer are coded in the script.

## Usage

```powershell
# Asks for the password, then produces PNG + animated GIF + HTML slideshow in .\QR_Output\<name>_<ID>\
.\ConvertTo-QRCodes.ps1 -Path .\secret.txt

# Less dense QR codes (easier to read), more error correction, HTML only
.\ConvertTo-QRCodes.ps1 -Path C:\temp\photo.jpg -ChunkSize 300 -ErrorCorrection Q -Format Html
```

If running scripts is blocked: `powershell -ExecutionPolicy Bypass -File .\ConvertTo-QRCodes.ps1 -Path .\secret.txt`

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

## Encryption (always on)

The password is asked twice, with masked input. The file is placed in a ZIP archive encrypted with **AES-256**, in the standard WinZip AE-2 format. It can be opened with 7-Zip, WinRAR, PeaZip, or ZArchiver on Android. Windows File Explorer, however, cannot open this type of archive.

The archive is built **entirely in memory**: the file is never written in clear text to disk, and the clear-text copy is wiped from the script's memory after encryption. The QR codes, the GIF, the HTML, `packets.txt` and `manifest.json` only contain the encrypted archive.

The format imposes the following choices:
- **Keys.** They are derived from the password with PBKDF2-HMAC-SHA1, 1000 iterations and a random 16-byte salt. The iteration count is fixed by the format, so **a long password** (a passphrase) is essential.
- **Encryption.** AES-256 in CTR mode.
- **Integrity.** An HMAC-SHA1 code detects any tampering or a wrong password.
- **What stays visible.** As with any encrypted ZIP archive, the **file name** and its **original size** appear in clear text in the archive headers. The content itself is encrypted.

The manifest (packet 0) describes the archive: `name` = `archive-<name without extension>.zip` (e.g. `archive-secret.zip`, which contains `secret.txt`), and `size`/`sha256` are those of the encrypted archive. It also adds `"container":"zip-aes256"`.

### What is produced

- `packet_0000.png`, `packet_0001.png`, …: one QR code per packet.
- `<name>.gif`: animated GIF that loops over all packets.
- `<name>.html`: standalone slideshow, recommended for the transfer. You can set the delay, pause (Space), go forward or back (arrows), switch to full screen (F), and replay only some packets (e.g. `0,3,7-9`) to fill in the missing ones.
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

## Reconstruction page: `Reconstruction.html`

It is a standalone, single-file HTML page, with no library and no network access.

1. Open the page, tap **Start camera** and film the `<name>.html` slideshow. The order does not matter, and a counter shows the progress.
2. If packets are missing, "copy" next to "Missing" gives a list such as `3,7-9`, to paste into the slideshow's "Packets" field.
3. When everything is received, the page checks the size and the SHA-256, then offers the download.
4. For an encrypted archive, there are two options:
   - **download the encrypted `.zip`**, to open later with a ZIP app;
   - **decrypt on the spot** by entering the password. A wrong password is reported and nothing is produced.

Other points:
- **Decoder.** The page uses the browser's native QR detector. If there is none (Chrome on Windows, Firefox…), a built-in decoder takes over without any visible change.
- **Resume.** Progress is kept if the page is reloaded. "Reset" clears it.
- **Without a camera.** "Import images" accepts PNGs, screenshots or `packets.txt`.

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
