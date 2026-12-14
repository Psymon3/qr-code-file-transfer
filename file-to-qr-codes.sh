#!/usr/bin/env bash
# =====================================================================================
#  file-to-qr-codes.sh: converts any file into a series of QR codes (PNG, animated GIF,
#  HTML slideshow). Linux / macOS equivalent of file-to-qr-codes.ps1, same output format
#  (QRF1, see FORMAT.md), read by qr-codes-to-file.html.
#
#  A password is always requested: the file is placed in a ZIP archive encrypted with
#  AES-256 (WinZip AE-2 format, opens with 7-Zip, WinRAR, ZArchiver...), built in memory,
#  or in an AES-256-GCM container (--encryption gcm). The file is never written in clear
#  text, and the QR codes only contain encrypted data.
#
#  100 % local: no network call at all. It only uses tools already on the machine:
#    - bash
#    - python3 (standard library only: zlib, hashlib, hmac, json; no pip package)
#    - qrencode (the QR encoder)
#  AES, GCM, the ZIP container, the PNG writer and the animated GIF writer are implemented
#  in this file. There is not a single URL in the code that runs.
# =====================================================================================
set -euo pipefail

SCRIPT_NAME=$(basename -- "$0")
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

usage() {
    cat <<EOF
Usage: $SCRIPT_NAME [options] FILE

Encrypts FILE (password asked twice), splits it into packets and writes one QR code per
packet: PNG images, an animated GIF and a standalone HTML slideshow, in
QR_Output/<name>_<ID>/ next to the script. Rebuild the file with qr-codes-to-file.html.

Options (equivalent .ps1 parameter in brackets):
  -o, --output-dir DIR       Output folder                                  [-OutputDirectory]
  -c, --chunk-size N         Data bytes per QR code, 1-2900 (default 500)   [-ChunkSize]
  -e, --error-correction L   L, M, Q or H (default M)                       [-ErrorCorrection]
  -V, --qr-version N         Forces QR version 1-40 (default 0 = auto)      [-Version]
  -s, --module-size N        Pixels per module, PNG and HTML (default 8)    [-ModuleSize]
      --gif-module-size N    Pixels per module in the GIF (default 4)       [-GifModuleSize]
  -b, --border N             White margin in modules, 0-32 (default 4)      [-Border]
  -f, --format LIST          Comma list of png,gif,html (default all)       [-Format]
  -d, --frame-delay MS       Display time per QR code, 20-60000 (def. 800)  [-FrameDelayMs]
      --encryption MODE      zip (default) or gcm                           [-Encryption]
      --kdf-iterations N     PBKDF2-SHA256 iterations for gcm (def. 600000) [-KdfIterations]
  -n, --output-name NAME     Archive name, e.g. perso-myarchive.zip         [-OutputName]
  -p, --qr-per-screen N      QR codes per screen / GIF frame: 1, 2 or 4     [-QrPerScreen]
  -q, --quick                Only the animated GIF, in the current folder   [-Quick]
      --password-file FILE   Read the password from the first line of FILE  [-Password]
                             ('-' = standard input), for automated use
  -h, --help                 Shows this help

Examples:
  $SCRIPT_NAME secret.txt
  $SCRIPT_NAME --quick secret.txt
  $SCRIPT_NAME -c 300 -e Q -f html photo.jpg
  $SCRIPT_NAME --encryption gcm -p 4 -c 250 secret.txt
EOF
}

die() { printf '%s: error: %s\n' "$SCRIPT_NAME" "$1" >&2; exit 1; }

# ------------------------------------------------------------------ dependencies
install_hint() {
    # $1 = space-separated missing commands (python3, qrencode)
    local id="" like="" pkgs=""
    if [ -r /etc/os-release ]; then
        id=$(. /etc/os-release; printf '%s' "${ID:-}")
        like=$(. /etc/os-release; printf '%s' "${ID_LIKE:-}")
    fi
    case " $id $like " in
        *" debian "*|*" ubuntu "*)
            echo "  sudo apt install $1" ;;
        *" fedora "*|*" rhel "*|*" centos "*)
            echo "  sudo dnf install $1" ;;
        *" arch "*)
            pkgs=${1/python3/python}; echo "  sudo pacman -S $pkgs" ;;
        *" suse "*|*" opensuse "*)
            echo "  sudo zypper install $1" ;;
        *" alpine "*)
            pkgs=${1/qrencode/libqrencode-tools}; echo "  sudo apk add $pkgs" ;;
        *)
            if [ "$(uname -s)" = Darwin ]; then
                pkgs=${1/python3/python}; echo "  brew install $pkgs"
            else
                echo "  Debian/Ubuntu: sudo apt install $1"
                echo "  Fedora/RHEL  : sudo dnf install $1"
                echo "  Arch         : sudo pacman -S ${1/python3/python}"
                echo "  openSUSE     : sudo zypper install $1"
                echo "  Alpine       : sudo apk add ${1/qrencode/libqrencode-tools}"
            fi ;;
    esac
}

check_dependencies() {
    local missing=""
    if ! command -v python3 >/dev/null 2>&1; then
        missing="python3"
    elif ! python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 6) else 1)' 2>/dev/null; then
        die "python3 is too old ($(python3 -V 2>&1)): version 3.6 or later is needed."
    fi
    if ! command -v qrencode >/dev/null 2>&1; then
        missing="${missing:+$missing }qrencode"
    elif ! printf 'A' | qrencode -t ASCII -o - >/dev/null 2>&1; then
        die "qrencode is too old: version 3.4 or later is needed (for -t ASCII)."
    fi
    if [ -n "$missing" ]; then
        {
            echo "$SCRIPT_NAME: missing tool(s): $missing"
            echo "Install with your package manager (this is the only step that uses the network):"
            install_hint "$missing"
        } >&2
        exit 1
    fi
}

# ------------------------------------------------------------------ arguments
INPUT=""; OUT_DIR=""; CHUNK=500; ECL=M; QRVER=0; MODSIZE=8; GIFMOD=4; BORDER=4
FORMATS="png,gif,html"; DELAY=800; ENC=zip; KDFITER=600000; OUT_NAME=""; PER=1; QUICK=0; PWFILE=""

need_value() { [ $# -ge 2 ] || die "option $1 needs a value (see --help)."; }
is_int() { [[ $1 =~ ^[0-9]+$ ]]; }
check_range() {  # name value min max
    is_int "$2" || die "$1 must be a whole number (got '$2')."
    [ "$((10#$2))" -ge "$3" ] && [ "$((10#$2))" -le "$4" ] || die "$1 must be between $3 and $4 (got $2)."
}

while [ $# -gt 0 ]; do
    case $1 in
        -h|--help) usage; exit 0 ;;
        -o|--output-dir) need_value "$@"; OUT_DIR=$2; shift 2 ;;
        -c|--chunk-size) need_value "$@"; CHUNK=$2; shift 2 ;;
        -e|--error-correction) need_value "$@"; ECL=$2; shift 2 ;;
        -V|--qr-version) need_value "$@"; QRVER=$2; shift 2 ;;
        -s|--module-size) need_value "$@"; MODSIZE=$2; shift 2 ;;
        --gif-module-size) need_value "$@"; GIFMOD=$2; shift 2 ;;
        -b|--border) need_value "$@"; BORDER=$2; shift 2 ;;
        -f|--format) need_value "$@"; FORMATS=$2; shift 2 ;;
        -d|--frame-delay) need_value "$@"; DELAY=$2; shift 2 ;;
        --encryption) need_value "$@"; ENC=$2; shift 2 ;;
        --kdf-iterations) need_value "$@"; KDFITER=$2; shift 2 ;;
        -n|--output-name) need_value "$@"; OUT_NAME=$2; shift 2 ;;
        -p|--qr-per-screen) need_value "$@"; PER=$2; shift 2 ;;
        -q|--quick) QUICK=1; shift ;;
        --password-file) need_value "$@"; PWFILE=$2; shift 2 ;;
        --) shift; [ $# -gt 0 ] && { INPUT=$1; shift; }; break ;;
        -?*) die "unknown option '$1' (see --help)." ;;
        *) [ -z "$INPUT" ] || die "only one file can be converted at a time."; INPUT=$1; shift ;;
    esac
done
[ $# -eq 0 ] || die "only one file can be converted at a time."
[ -n "$INPUT" ] || { usage >&2; exit 1; }

check_range "--chunk-size" "$CHUNK" 1 2900
check_range "--qr-version" "$QRVER" 0 40
check_range "--module-size" "$MODSIZE" 1 64
check_range "--gif-module-size" "$GIFMOD" 1 64
check_range "--border" "$BORDER" 0 32
check_range "--frame-delay" "$DELAY" 20 60000
check_range "--kdf-iterations" "$KDFITER" 100000 100000000
ECL=$(printf '%s' "$ECL" | tr '[:lower:]' '[:upper:]')
case $ECL in L|M|Q|H) ;; *) die "--error-correction must be L, M, Q or H (got '$ECL')." ;; esac
ENC=$(printf '%s' "$ENC" | tr '[:upper:]' '[:lower:]')
case $ENC in zip|gcm) ;; *) die "--encryption must be zip or gcm (got '$ENC')." ;; esac
case $PER in 1|2|4) ;; *) die "--qr-per-screen must be 1, 2 or 4 (got '$PER')." ;; esac
FORMATS=$(printf '%s' "$FORMATS" | tr '[:upper:]' '[:lower:]' | tr -d ' ')
IFS=',' read -r -a _fmts <<<"$FORMATS"
[ ${#_fmts[@]} -gt 0 ] || die "--format needs at least one of png, gif, html."
for _f in "${_fmts[@]}"; do
    case $_f in png|gif|html) ;; *) die "--format accepts png, gif and html (got '$_f')." ;; esac
done
[ -e "$INPUT" ] || die "'$INPUT' does not exist."
[ ! -d "$INPUT" ] || die "'$INPUT' is a folder, not a file."
[ -r "$INPUT" ] || die "'$INPUT' cannot be read."
if [ -n "$PWFILE" ] && [ "$PWFILE" != "-" ]; then
    [ -r "$PWFILE" ] || die "password file '$PWFILE' cannot be read."
fi

check_dependencies

# ------------------------------------------------------------------ the work (Python, standard library only)
# -I: isolated mode, ignores PYTHON* variables, the user's site-packages and the current folder.
read -r -d '' PY_CODE <<'PYEOF' || true
import sys, os, re, zlib, hashlib, hmac, json, struct, subprocess, time, getpass, base64, html

(path, out_dir, chunk, ecl, qrver, modsize, gifmod, border, formats, delay, enc, kdfiter,
 out_name, per, quick, pwfile, script_dir) = sys.argv[1:]
chunk, qrver, modsize, gifmod, border = int(chunk), int(qrver), int(modsize), int(gifmod), int(border)
delay, kdfiter, per, quick = int(delay), int(kdfiter), int(per), quick == '1'
formats = set(formats.split(','))

def fail(msg):
    sys.stderr.write('file-to-qr-codes: error: ' + msg + '\n')
    sys.exit(1)

# ------------------------------------------------------------ AES-256 (encryption only)
def _xt(a):
    a <<= 1
    return (a ^ 0x11B) if a & 0x100 else a

SBOX = [0] * 256
_p = _q = 1
while True:                                   # S-box from the multiplicative inverse in GF(2^8)
    _p = (_p ^ ((_p << 1) & 0xFF) ^ (0x1B if _p & 0x80 else 0)) & 0xFF
    _q ^= _q << 1; _q ^= _q << 2; _q ^= _q << 4; _q &= 0xFF
    if _q & 0x80: _q ^= 0x09
    _x = _q ^ ((_q << 1 | _q >> 7) & 0xFF) ^ ((_q << 2 | _q >> 6) & 0xFF) ^ ((_q << 3 | _q >> 5) & 0xFF) ^ ((_q << 4 | _q >> 4) & 0xFF)
    SBOX[_p] = _x ^ 0x63
    if _p == 1: break
SBOX[0] = 0x63
T0 = []
for _s in SBOX:
    _s2 = _xt(_s) & 0xFF
    T0.append((_s2 << 24) | (_s << 16) | (_s << 8) | (_s2 ^ _s))
T1 = [((t >> 8) | (t << 24)) & 0xFFFFFFFF for t in T0]
T2 = [((t >> 16) | (t << 16)) & 0xFFFFFFFF for t in T0]
T3 = [((t >> 24) | (t << 8)) & 0xFFFFFFFF for t in T0]

def aes256_expand(key):
    w = list(struct.unpack('>8I', bytes(key)))
    rcon = 1
    for i in range(8, 60):
        t = w[i - 1]
        if i % 8 == 0:
            t = ((t << 8) & 0xFFFFFFFF) | (t >> 24)
            t = (SBOX[t >> 24] << 24 | SBOX[(t >> 16) & 255] << 16 | SBOX[(t >> 8) & 255] << 8 | SBOX[t & 255]) ^ (rcon << 24)
            rcon = _xt(rcon) & 0xFF
        elif i % 8 == 4:
            t = SBOX[t >> 24] << 24 | SBOX[(t >> 16) & 255] << 16 | SBOX[(t >> 8) & 255] << 8 | SBOX[t & 255]
        w.append(w[i - 8] ^ t)
    return w

def aes256_ecb(w, data):
    """Encrypts data (a multiple of 16 bytes) block by block."""
    out = bytearray(len(data))
    S = SBOX
    for o in range(0, len(data), 16):
        s0, s1, s2, s3 = struct.unpack_from('>4I', data, o)
        s0 ^= w[0]; s1 ^= w[1]; s2 ^= w[2]; s3 ^= w[3]
        k = 4
        for _ in range(13):
            t0 = T0[s0 >> 24] ^ T1[(s1 >> 16) & 255] ^ T2[(s2 >> 8) & 255] ^ T3[s3 & 255] ^ w[k]
            t1 = T0[s1 >> 24] ^ T1[(s2 >> 16) & 255] ^ T2[(s3 >> 8) & 255] ^ T3[s0 & 255] ^ w[k + 1]
            t2 = T0[s2 >> 24] ^ T1[(s3 >> 16) & 255] ^ T2[(s0 >> 8) & 255] ^ T3[s1 & 255] ^ w[k + 2]
            t3 = T0[s3 >> 24] ^ T1[(s0 >> 16) & 255] ^ T2[(s1 >> 8) & 255] ^ T3[s2 & 255] ^ w[k + 3]
            s0, s1, s2, s3 = t0, t1, t2, t3
            k += 4
        struct.pack_into('>4I', out, o,
            (S[s0 >> 24] << 24 | S[(s1 >> 16) & 255] << 16 | S[(s2 >> 8) & 255] << 8 | S[s3 & 255]) ^ w[56],
            (S[s1 >> 24] << 24 | S[(s2 >> 16) & 255] << 16 | S[(s3 >> 8) & 255] << 8 | S[s0 & 255]) ^ w[57],
            (S[s2 >> 24] << 24 | S[(s3 >> 16) & 255] << 16 | S[(s0 >> 8) & 255] << 8 | S[s1 & 255]) ^ w[58],
            (S[s3 >> 24] << 24 | S[(s0 >> 16) & 255] << 16 | S[(s1 >> 8) & 255] << 8 | S[s2 & 255]) ^ w[59])
    return out

def xor_bytes(a, b):
    n = len(a)
    if n == 0: return bytearray()
    return bytearray((int.from_bytes(a, 'big') ^ int.from_bytes(b[:n], 'big')).to_bytes(n, 'big'))

# Self-test against the FIPS-197 AES-256 vector, so a broken table can never go unnoticed.
if aes256_ecb(aes256_expand(bytes(range(32))), bytes.fromhex('00112233445566778899aabbccddeeff')).hex() != '8ea2b7ca516745bfeafc49904b496089':
    fail('AES self-test failed.')

def deflate_raw(data):
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    return c.compress(bytes(data)) + c.flush()

# ------------------------------------------------------------ WinZip AE-2 archive (AES-256-CTR + HMAC-SHA1)
def new_aes_zip(data, entry_name, pw, mtime):
    comp = deflate_raw(data); method = 8
    if len(comp) >= len(data): comp = bytes(data); method = 0
    salt = os.urandom(16)
    dk = bytearray(hashlib.pbkdf2_hmac('sha1', bytes(pw), salt, 1000, 66))
    aes_key, mac_key, pwv = dk[0:32], dk[32:64], bytes(dk[64:66])
    w = aes256_expand(aes_key)
    nblocks = (len(comp) + 15) // 16
    ctr = b''.join(struct.pack('<I12x', b + 1) for b in range(nblocks))   # little-endian counter from 1
    ks = aes256_ecb(w, ctr)
    cipher = xor_bytes(comp, ks)
    auth = hmac.new(bytes(mac_key), cipher, hashlib.sha1).digest()[:10]
    for buf in (ks, dk, aes_key, mac_key): buf[:] = bytes(len(buf))
    del w[:]
    name = entry_name.encode('utf-8', 'replace')
    t = time.localtime(mtime)
    year = max(1980, t.tm_year)
    dos_time = (t.tm_hour << 11) | (t.tm_min << 5) | (t.tm_sec // 2)
    dos_date = ((year - 1980) << 9) | (t.tm_mon << 5) | t.tm_mday
    comp_size = 16 + 2 + len(cipher) + 10
    flags = 0x0801                                      # bit 0: encrypted, bit 11: UTF-8 name
    extra = bytes([0x01, 0x99, 7, 0, 2, 0, 0x41, 0x45, 3, method, 0])   # 0x9901, AE-2, "AE", AES-256, method
    local = struct.pack('<IHHHHHIIIHH', 0x04034b50, 51, flags, 99, dos_time, dos_date, 0, comp_size,
                        len(data), len(name), len(extra)) + name + extra + salt + pwv + bytes(cipher) + auth
    cd = struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, 51, 51, flags, 99, dos_time, dos_date, 0, comp_size,
                     len(data), len(name), len(extra), 0, 0, 0, 0x20, 0) + name + extra
    end = struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, 1, 1, len(cd), len(local), 0)
    return local + cd + end

# ------------------------------------------------------------ AES-256-GCM container (.qrfe)
def ghash_tables(h):
    V = []
    v = int.from_bytes(h, 'big')
    for _ in range(128):                               # V[k] = H * x^k (GCM bit-reflected field)
        V.append(v)
        v = (v >> 1) ^ (0xE1 << 120) if v & 1 else v >> 1
    T = []
    for j in range(16):                                # T[j][b] = (byte b at position j) * H
        row = [0] * 256
        for t in range(7, -1, -1):                     # low bits first: row[b - bit] is ready
            bit = 128 >> t; vk = V[8 * j + t]
            for b in range(bit, 2 * bit):
                row[b] = row[b - bit] ^ vk
        T.append(row)
    return T

def ghash(T, aad, cipher):
    y = 0
    def blocks(buf):
        for o in range(0, len(buf), 16):
            yield int.from_bytes(bytes(buf[o:o + 16]).ljust(16, b'\0'), 'big')
    lens = ((len(aad) * 8) << 64) | (len(cipher) * 8)
    for x in list(blocks(aad)) + list(blocks(cipher)) + [lens]:
        y ^= x
        z = 0
        for j in range(16):
            z ^= T[j][(y >> (120 - 8 * j)) & 255]
        y = z
    return y.to_bytes(16, 'big')

def aes_gcm_encrypt(key, nonce, plain, aad):
    w = aes256_expand(key)
    nblocks = (len(plain) + 15) // 16 + 1
    ctr = b''.join(nonce + struct.pack('>I', b + 1) for b in range(nblocks))   # J0, J0+1, ...
    ks = aes256_ecb(w, ctr)
    hk = aes256_ecb(w, bytes(16))
    cipher = xor_bytes(plain, ks[16:])
    s = ghash(ghash_tables(hk), aad, cipher)
    tag = xor_bytes(s, ks[:16])
    ks[:] = bytes(len(ks)); del w[:]
    return bytes(cipher) + bytes(tag)

def new_gcm_container(data, entry_name, pw, iterations):
    comp = deflate_raw(data); method = 8
    if len(comp) >= len(data): comp = bytes(data); method = 0
    name = entry_name.encode('utf-8', 'replace')
    plain = bytearray(struct.pack('>H', len(name)) + name + bytes([method]) + comp)
    salt = os.urandom(16); nonce = os.urandom(12)
    hdr = b'QRFE' + bytes([1]) + struct.pack('>I', iterations) + salt + nonce
    key = bytearray(hashlib.pbkdf2_hmac('sha256', bytes(pw), salt, iterations, 32))
    ct = aes_gcm_encrypt(key, nonce, plain, hdr)
    key[:] = bytes(32); plain[:] = bytes(len(plain))
    return hdr + ct

# ------------------------------------------------------------ Base45, PNG, GIF
B45 = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:'

def base45(b):
    out = []
    for i in range(0, len(b) - 1, 2):
        v = b[i] * 256 + b[i + 1]
        out.append(B45[v % 45] + B45[(v // 45) % 45] + B45[v // 2025])
    if len(b) % 2:
        v = b[-1]
        out.append(B45[v % 45] + B45[v // 45])
    return ''.join(out)

def png_chunk(typ, data):
    return struct.pack('>I', len(data)) + typ + data + struct.pack('>I', zlib.crc32(typ + data) & 0xFFFFFFFF)

def qr_png(m, n, scale, brd):
    """1-bit grayscale PNG of matrix m (list of rows of 0/1, 1 = dark)."""
    dim = (n + 2 * brd) * scale
    pad = (-dim) % 8
    white = b'\0' + int('1' * (dim + pad), 2).to_bytes((dim + pad) // 8, 'big')
    raw = []
    raw.extend([white] * (brd * scale))
    for row in m:
        bits = '1' * (brd * scale) + ''.join(('0' if c else '1') * scale for c in row) + '1' * (brd * scale + pad)
        line = b'\0' + int(bits, 2).to_bytes((dim + pad) // 8, 'big')
        raw.extend([line] * scale)
    raw.extend([white] * (brd * scale))
    ihdr = struct.pack('>IIBBBBB', dim, dim, 1, 0, 0, 0, 0)
    return (b'\x89PNG\r\n\x1a\n' + png_chunk(b'IHDR', ihdr) +
            png_chunk(b'IDAT', zlib.compress(b''.join(raw), 9)) + png_chunk(b'IEND', b''))

def gif_lzw(m, w, h, scale, brd):
    """LZW data of one frame (2 colors, minimum code size 2), as in the .ps1."""
    dim = (w + 2 * brd) * scale
    out = bytearray()
    dic = [0] * 16384
    code_size = 3; nxt = 6
    acc = 4; nbits = 3                                  # CLEAR code first
    prefix = -1
    blank = [0] * dim
    rows = [blank] * (brd)
    for row in m:
        px = [0] * (brd * scale)
        for c in row: px.extend([c] * scale)
        px.extend([0] * (brd * scale))
        rows.append(px)
    rows.extend([blank] * brd)
    for px in rows:
        for _ in range(scale):
            for k in px:
                if prefix < 0:
                    prefix = k; continue
                key = (prefix << 2) | k
                c = dic[key]
                if c:
                    prefix = c; continue
                acc |= prefix << nbits; nbits += code_size
                while nbits >= 8:
                    out.append(acc & 255); acc >>= 8; nbits -= 8
                if nxt == 4096:
                    acc |= 4 << nbits; nbits += code_size
                    while nbits >= 8:
                        out.append(acc & 255); acc >>= 8; nbits -= 8
                    dic = [0] * 16384
                    nxt = 6; code_size = 3
                else:
                    if nxt >= (1 << code_size): code_size += 1
                    dic[key] = nxt; nxt += 1
                prefix = k
    acc |= prefix << nbits; nbits += code_size
    while nbits >= 8:
        out.append(acc & 255); acc >>= 8; nbits -= 8
    if nxt == (1 << code_size) and code_size < 12: code_size += 1
    acc |= 5 << nbits; nbits += code_size              # EOI code
    while nbits > 0:
        out.append(acc & 255); acc >>= 8; nbits -= 8
    return bytes(out)

def join_matrices(mats, n, brd, k):
    """k QR codes side by side (2 = 2x1, 4 = 2x2), each with its own margin, like the slideshow."""
    cols = min(2, k); rws = -(-k // cols)
    cell = n + 2 * brd
    w = cols * cell - 2 * brd; h = rws * cell - 2 * brd
    frames = []
    count = len(mats)
    for f in range(-(-count // k)):
        big = [[0] * w for _ in range(h)]
        for j in range(k):
            q = f * k + j
            if q >= count:
                if count <= k: break
                q %= count                               # last frame: wrap around, as in the HTML
            x0 = (j % cols) * cell; y0 = (j // cols) * cell
            for y in range(n): big[y0 + y][x0:x0 + n] = mats[q][y]
        frames.append(big)
    return frames, w, h

def write_gif(fpath, mats, n, scale, brd, delay_ms, k, progress):
    w = h = n
    if k > 1 and len(mats) > 1:
        mats, w, h = join_matrices(mats, n, brd, k)
    dw = (w + 2 * brd) * scale; dh = (h + 2 * brd) * scale
    delay_cs = max(2, int(round(delay_ms / 10.0)))
    with open(fpath, 'wb') as fs:
        fs.write(b'GIF89a' + struct.pack('<HH', dw, dh) + bytes([0x80, 0, 0, 255, 255, 255, 0, 0, 0]))
        fs.write(bytes([0x21, 0xFF, 0x0B]) + b'NETSCAPE2.0' + bytes([3, 1, 0, 0, 0]))   # infinite loop
        for i, m in enumerate(mats):
            progress('Animated GIF', i + 1, len(mats))
            fs.write(bytes([0x21, 0xF9, 4, 4]) + struct.pack('<H', delay_cs) + bytes([0, 0]))
            fs.write(b'\x2C' + struct.pack('<HHHH', 0, 0, dw, dh) + bytes([0, 2]))
            lzw = gif_lzw(m, w, h, scale, brd)
            for o in range(0, len(lzw), 255):
                part = lzw[o:o + 255]
                fs.write(bytes([len(part)]) + part)
            fs.write(b'\0')
        fs.write(b'\x3B')

# ------------------------------------------------------------ QR codes (qrencode)
def qr_matrix(text, ver, level):
    """Runs qrencode (locally) and returns (size, rows of 0/1)."""
    try:
        r = subprocess.run(['qrencode', '-t', 'ASCII', '-m', '0', '-l', level, '-v', str(ver), '-o', '-'],
                           input=text.encode('ascii'), stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    except OSError as e:
        fail('cannot run qrencode: %s' % e)
    if r.returncode != 0:
        return None
    lines = [l for l in r.stdout.decode('ascii').split('\n') if l]
    rows = [[1 if l[2 * x] == '#' else 0 for x in range(len(l) // 2)] for l in lines]
    n = len(rows)
    if n < 21 or any(len(row) != n for row in rows):
        fail('unexpected output from qrencode.')
    return n, rows

HTML_TEMPLATE = r"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; base-uri 'none'; form-action 'none'">
<title>QR &#8211; __NAME__</title>
<style>
html,body{margin:0;height:100%;background:#fff;color:#222;font-family:"Segoe UI",Arial,sans-serif}
#wrap{display:flex;flex-direction:column;height:100%}
#stage{flex:1;min-height:0;display:grid;gap:8px;padding:8px;box-sizing:border-box;place-content:center}
.cell{display:flex;flex-direction:column;align-items:center;min-width:0;min-height:0}
.cell img{display:block;image-rendering:pixelated;image-rendering:crisp-edges}
.cell span{display:none;font-size:12px;line-height:14px;height:14px;color:#666}
#stage.grid .cell span{display:block}
.cell.off{visibility:hidden}
#bar{display:flex;gap:10px;align-items:center;flex-wrap:wrap;padding:8px 12px;border-top:1px solid #ddd;font-size:14px}
#count{font-weight:600;font-size:16px;min-width:11em}
button{font:inherit;padding:4px 12px;cursor:pointer}
input,select{font:inherit}
#delay{width:6em}
#only{width:12em}
#sizebox button{padding:4px 9px}
#info{color:#666;margin-left:auto}
#keys{color:#666;font-size:12px}
#goto{position:fixed;top:12px;left:50%;transform:translateX(-50%);background:#ffe066;color:#222;font-size:28px;font-weight:600;padding:6px 18px;border-radius:8px;box-shadow:0 2px 8px rgba(0,0,0,.25);display:none}
.hide{display:none!important}
</style>
</head>
<body>
<div id="wrap">
  <div id="stage"></div>
  <div id="bar">
    <span id="count"></span>
    <button id="prev" title="Left arrow, - (numpad)">&#9664;</button>
    <button id="play" title="Space">Pause</button>
    <button id="next" title="Right arrow, + (numpad)">&#9654;</button>
    <label title=". (numpad) or G">View <select id="view"><option value="slide">Slideshow</option><option value="grid">Grid (many per page)</option></select></label>
    <label id="perbox">Per screen <select id="per"><option>1</option><option>2</option><option>4</option></select></label>
    <span id="sizebox" class="hide">QR size <button id="smaller" title="/ (numpad)">&#8722;</button> <button id="bigger" title="* (numpad)">+</button> <span id="fit"></span></span>
    <label>Delay <input id="delay" type="number" min="50" max="60000" step="50" value="__DELAY__"> ms</label>
    <label>Packets <input id="only" type="text" placeholder="all (e.g. 0,3,7-9)"></label>
    <button id="fs" title="F">Full screen</button>
    <span id="keys" class="hide">Keys (numpad too): + &#8722; or arrows: page &#183; number then Enter: go to page &#183; * /: QR size &#183; .: view</span>
    <span id="info">__NAME__ &#183; __SIZE__ bytes &#183; __TOTAL__ packets &#183; QR v__VERSION__-__ECL__ &#183; ID __ID__</span>
  </div>
</div>
<div id="goto"></div>
<script>
var F=[
__FRAMES__
];
// Modules across one QR image, quiet zone included: the grid keeps at least 'mod' screen pixels per module.
var MODS=+'__MODULES__'||(17+4*(+'__VERSION__'||10)+8),GAP=8,LAB=14;
var list=[],pos=0,timer=null,playing=true,cells=[],mode='slide',K=1,mod=4,buf='';
function $(id){return document.getElementById(id);}
var stage=$('stage'),cnt=$('count'),delay=$('delay'),only=$('only'),play=$('play'),per=$('per'),view=$('view'),gotoBox=$('goto');
per.value='__PERSCREEN__';
function n(){return mode==='grid'?K:Math.max(1,Math.min(+per.value||1,list.length||1));}
function layout(){var W=stage.clientWidth-16,H=stage.clientHeight-16,k,c,r,side,lab=0;
  if(mode==='grid'){lab=LAB;var min=mod*MODS;
    var cm=Math.max(1,Math.floor((W+GAP)/(min+GAP))),rm=Math.max(1,Math.floor((H+GAP)/(min+lab+GAP)));
    k=Math.max(1,Math.min(cm*rm,list.length));side=0;
    for(var cc=1;cc<=k;cc++){var rr=Math.ceil(k/cc),s=Math.floor(Math.min((W-GAP*(cc-1))/cc,(H-GAP*(rr-1))/rr-lab));
      if(s>side){side=s;c=cc;r=rr;}}
    K=k;pos=Math.floor(pos/k)*k;
    $('fit').textContent='('+k+' per page)';}
  else{k=n();var wide=W>=H;c=k===1?1:k===2?(wide?2:1):2;r=Math.ceil(k/c);
    side=Math.floor(Math.min((W-GAP*(c-1))/c,(H-GAP*(r-1))/r));}
  side=Math.max(20,side);
  stage.style.gridTemplateColumns='repeat('+c+','+side+'px)';stage.style.gridTemplateRows='repeat('+r+','+(side+lab)+'px)';
  while(cells.length<k){var d=document.createElement('div'),im=document.createElement('img'),sp=document.createElement('span');
    d.className='cell';im.alt='QR code';d.appendChild(im);d.appendChild(sp);stage.appendChild(d);cells.push(d);}
  while(cells.length>k)stage.removeChild(cells.pop());
  for(var j=0;j<cells.length;j++){var m=cells[j].firstChild;m.style.width=m.style.height=side+'px';}}
function all(){var a=[];for(var i=0;i<F.length;i++)a.push(i);return a;}
function parse(s){var r=[],seen={};s.split(/[,; ]+/).forEach(function(p){
  if(!p)return;var m=p.match(/^(\d+)(?:-(\d+))?$/);if(!m)return;
  var a=+m[1],b=m[2]===undefined?a:+m[2];if(a>b){var t=a;a=b;b=t;}
  for(var i=a;i<=b&&i<F.length;i++)if(!seen[i]){seen[i]=1;r.push(i);}});
  r.sort(function(x,y){return x-y;});return r.length?r:all();}
function pages(){return Math.max(1,Math.ceil(list.length/K));}
function show(){var k=n(),shown=[];
  for(var j=0;j<cells.length;j++){var p=pos+j,c=cells[j];
    if(j<k&&(p<list.length||(mode!=='grid'&&list.length>k))){var i=list[p%list.length];
      c.firstChild.src=F[i];c.lastChild.textContent='#'+i;c.className='cell';shown.push(i);}
    else c.className='cell off';}
  if(mode==='grid')cnt.textContent='Page '+(Math.floor(pos/K)+1)+' / '+pages()+' \u00b7 packets '+shown[0]+
    (shown.length>1?(list.length<F.length?' \u2026 ':'\u2013')+shown[shown.length-1]:'')+' / '+(F.length-1);
  else cnt.textContent=(shown.length>1?'Packets '+shown.join(', '):'Packet '+shown[0])+' / '+(F.length-1)+
    (list.length<F.length?'  ('+(pos+1)+'/'+list.length+')':'');}
function step(d){if(mode==='grid'){var P=pages();pos=((Math.floor(pos/K)+d)%P+P)%P*K;}
  else pos=(pos+d*n()+list.length*n())%list.length;show();}
function jump(end){pos=end?(mode==='grid'?(pages()-1)*K:Math.max(0,list.length-n())):0;show();}
function go(num){if(mode==='grid')pos=(Math.min(Math.max(num,1),pages())-1)*K;
  else{var i=0;while(i<list.length-1&&list[i]<num)i++;pos=i;}show();}
function schedule(){clearInterval(timer);timer=null;
  if(playing)timer=setInterval(function(){step(1);},Math.max(50,+delay.value||800));
  play.textContent=playing?'Pause':'Play';}
function toggle(){playing=!playing;schedule();}
function setMode(m){mode=m;view.value=m;var g=m==='grid';
  stage.className=g?'grid':'';$('perbox').classList.toggle('hide',g);$('sizebox').classList.toggle('hide',!g);$('keys').classList.toggle('hide',!g);
  if(g)playing=false;layout();show();schedule();}
function resize(d){var o=K;   // change the minimum module size until the number per page changes
  do{mod+=d;layout();}while(K===o&&mod>2&&mod<40);if(K===o){mod=Math.max(2,Math.min(40,mod));}show();}
function setBuf(s){buf=s;gotoBox.textContent=(mode==='grid'?'Page ':'Packet ')+buf+'_';gotoBox.style.display=buf?'block':'none';}
$('prev').onclick=function(){step(-1);};
$('next').onclick=function(){step(1);};
$('smaller').onclick=function(){resize(-1);};
$('bigger').onclick=function(){resize(1);};
play.onclick=toggle;
delay.onchange=schedule;
only.onchange=function(){list=parse(only.value);pos=0;layout();show();schedule();};
per.onchange=function(){pos=0;layout();show();per.blur();};
view.onchange=function(){setMode(view.value);view.blur();};
window.addEventListener('resize',function(){layout();show();});
$('fs').onclick=function(){var e=document.documentElement;
  if(!document.fullscreenElement){if(e.requestFullscreen)e.requestFullscreen();}else document.exitFullscreen();};
document.addEventListener('keydown',function(e){if(e.target.tagName==='INPUT'||e.ctrlKey||e.altKey||e.metaKey)return;
  var k=e.key,h=true;
  if(/^[0-9]$/.test(k)){if(buf.length<6)setBuf(buf+k);}
  else if(k==='Backspace'&&buf)setBuf(buf.slice(0,-1));
  else if(k==='Escape'&&buf)setBuf('');
  else if(k==='Enter'){if(buf){var v=+buf;setBuf('');go(v);}else step(1);}
  else if(k===' '||k==='Insert')toggle();
  else if(k==='ArrowRight'||k==='ArrowDown'||k==='PageDown'||k==='+')step(1);
  else if(k==='ArrowLeft'||k==='ArrowUp'||k==='PageUp'||k==='-')step(-1);
  else if(k==='Home')jump(0);else if(k==='End')jump(1);
  else if(k==='*'){if(mode==='grid')resize(1);}
  else if(k==='/'){if(mode==='grid')resize(-1);}
  else if(k==='.'||k===','||k==='Delete'||k==='Decimal'||e.code==='NumpadDecimal'||k==='g'||k==='G')setMode(mode==='grid'?'slide':'grid');
  else if(k==='f'||k==='F')$('fs').click();
  else h=false;
  if(h)e.preventDefault();});
list=all();setMode('slide');
</script>
</body>
</html>"""

# ------------------------------------------------------------ main program
t_start = time.time()
tty = sys.stderr.isatty()
def progress(what, i, total):
    if tty:
        sys.stderr.write('\r%s: %d / %d ' % (what, i, total))
        if i == total: sys.stderr.write('\r' + ' ' * (len(what) + 24) + '\r')
        sys.stderr.flush()

def read_password():
    if pwfile:
        try:
            if pwfile == '-':
                raw = sys.stdin.buffer.readline()
            else:
                with open(pwfile, 'rb') as f: raw = f.readline()
        except OSError as e:
            fail('cannot read the password file: %s' % e)
        pw = bytearray(raw.rstrip(b'\r\n'))
        if not pw: fail('the password cannot be empty.')
        return pw
    try:
        os.close(os.open('/dev/tty', os.O_RDWR))      # masked input needs a terminal
    except OSError:
        fail('no terminal to type the password in: use --password-file FILE (or - for standard input).')
    for _ in range(3):
        try:
            p1 = getpass.getpass('Encryption password: ')
            p2 = getpass.getpass('Confirm the password: ')
        except (EOFError, KeyboardInterrupt):
            sys.stderr.write('\n'); fail('password not entered (no terminal? use --password-file).')
        b1 = bytearray(p1.encode('utf-8')); b2 = bytearray(p2.encode('utf-8'))
        p1 = p2 = None
        same = hmac.compare_digest(bytes(b1), bytes(b2))
        b2[:] = bytes(len(b2))
        if not b1:
            sys.stderr.write('WARNING: the password cannot be empty.\n'); continue
        if not same:
            b1[:] = bytes(len(b1)); sys.stderr.write('WARNING: the two entries do not match.\n'); continue
        return b1
    fail('password not confirmed.')

src_name = os.path.basename(path)
st = os.stat(path)
with open(path, 'rb') as f:
    file_bytes = bytearray(f.read())
file_len = len(file_bytes)

pw = read_password()
if enc == 'gcm':
    print('Deriving the key (PBKDF2-SHA256, %d iterations)...' % kdfiter, flush=True)
    archive = new_gcm_container(file_bytes, src_name, pw, kdfiter)
    container = 'aes256-gcm'; ext = '.qrfe'
else:
    archive = new_aes_zip(file_bytes, src_name, pw, st.st_mtime)
    container = 'zip-aes256'; ext = '.zip'
pw[:] = bytes(len(pw))
file_bytes[:] = bytes(file_len)                       # wipe the clear-text copy (best effort in Python)

if out_name:
    display = out_name.strip()
    if not display or any(c in display for c in '/\\:<>|?*"\0') or display in ('.', '..'):
        fail("--output-name '%s' must be a plain file name, without a folder or invalid characters." % out_name)
    if not display.lower().endswith(ext): display += ext
    out_base = re.sub(r'[^\w\-.]', '_', os.path.splitext(display)[0])
else:
    base = os.path.splitext(src_name)[0] or src_name.lstrip('.')
    display = 'archive-' + base + ext                 # secret.txt -> archive-secret.zip (secret.txt inside)
    out_base = re.sub(r'[^\w\-.]', '_', base)
if not out_base: out_base = 'archive'

sha_hex = hashlib.sha256(archive).hexdigest()
file_id = sha_hex[:8].upper()
payload = archive
data_packets = -(-len(payload) // chunk)
total = data_packets + 1

manifest = json.dumps({'format': 'QRF1', 'name': display, 'size': len(archive), 'sha256': sha_hex,
                       'encoding': 'none', 'payload': len(payload), 'chunk': chunk, 'packets': total,
                       'container': container}, separators=(',', ':'), ensure_ascii=False)
manifest_bytes = manifest.encode('utf-8')

def frame_text(index, b):
    return 'QRF1:%s:%d:%d:%08X:%s' % (file_id, index, total, zlib.crc32(b) & 0xFFFFFFFF, base45(b))

frames = [frame_text(0, manifest_bytes)]
for p in range(1, data_packets + 1):
    frames.append(frame_text(p, payload[(p - 1) * chunk:p * chunk]))

if out_name: print('File         : %s (%d bytes)' % (src_name, file_len))
else: print('File         : %s (%d bytes)' % (os.path.abspath(path), file_len))
if enc == 'gcm': print('Encryption   : AES-256-GCM, PBKDF2-SHA256 %d iterations -> %s (%d bytes)' % (kdfiter, display, len(archive)))
else: print('Encryption   : AES-256 ZIP archive %s (%d bytes)' % (display, len(archive)))
print('SHA-256      : %s' % sha_hex, flush=True)

# Version: the smallest one that holds the longest packet (or the forced one); same for the whole series
longest = max(frames, key=len)
r = qr_matrix(longest, qrver or 1, ecl)
if r is None or (qrver and r[0] != 17 + 4 * qrver):
    if qrver: fail('a packet (%d characters) does not fit in a version %d-%s QR code. Reduce --chunk-size or increase --qr-version.' % (len(longest), qrver, ecl))
    fail('a packet (%d characters) does not fit in a version 40-%s QR code. Reduce --chunk-size.' % (len(longest), ecl))
n = r[0]; ver = (n - 17) // 4
print('Packets      : %d (1 manifest + %d data packets of up to %d bytes)' % (total, data_packets, chunk))
print('QR code      : version %d-%s, %d x %d modules' % (ver, ecl, n, n), flush=True)

if quick:
    formats = {'gif'}
    if not out_dir: out_dir = os.getcwd()
elif not out_dir:
    root = script_dir if os.access(script_dir, os.W_OK) else os.getcwd()
    out_dir = os.path.join(root, 'QR_Output', '%s_%s' % (out_base, file_id))
os.makedirs(out_dir, exist_ok=True)
out_dir = os.path.realpath(out_dir)
pad = max(4, len(str(total - 1)))
want_png, want_gif, want_html = 'png' in formats, 'gif' in formats, 'html' in formats

mats = []; uris = []
for i, text in enumerate(frames):
    progress('Generating QR codes', i + 1, total)
    r = qr_matrix(text, ver, ecl)
    if r is None or r[0] != n: fail('qrencode could not encode packet %d at version %d.' % (i, ver))
    m = r[1]
    if want_gif: mats.append(m)
    if want_png or want_html:
        png = qr_png(m, n, modsize, border)
        if want_png:
            with open(os.path.join(out_dir, 'packet_%s.png' % str(i).zfill(pad)), 'wb') as f: f.write(png)
        if want_html:
            uris.append('"data:image/png;base64,' + base64.b64encode(png).decode('ascii') + '"')

if not quick:
    with open(os.path.join(out_dir, 'manifest.json'), 'w', encoding='utf-8', newline='\n') as f: f.write(manifest)
    with open(os.path.join(out_dir, 'packets.txt'), 'w', encoding='utf-8', newline='\n') as f: f.write('\n'.join(frames) + '\n')

if want_html:
    page = HTML_TEMPLATE
    for k, v in (('__NAME__', html.escape(display)), ('__SIZE__', str(len(archive))), ('__TOTAL__', str(total)),
                 ('__VERSION__', str(ver)), ('__ECL__', ecl), ('__ID__', file_id), ('__DELAY__', str(delay)),
                 ('__PERSCREEN__', str(per)), ('__MODULES__', str(n + 2 * border)), ('__FRAMES__', ',\n'.join(uris))):
        page = page.replace(k, v)
    with open(os.path.join(out_dir, out_base + '.html'), 'w', encoding='utf-8', newline='\n') as f: f.write(page)

gif_name = None
if want_gif:
    gif_name = out_base + '.gif'
    if quick and os.path.exists(os.path.join(out_dir, gif_name)):   # never replace one of the user's files
        gif_name = '%s_%s.gif' % (out_base, file_id)
    write_gif(os.path.join(out_dir, gif_name), mats, n, gifmod, border, delay, per, progress)

print('')
print('Done in %.1f s -> %s' % (time.time() - t_start, out_dir))
if want_png: print('  PNG  : packet_%s.png ... (%d images)' % ('0' * pad, total))
if want_gif: print('  GIF  : %s' % gif_name)
if want_html: print('  HTML : %s.html (open in a browser, full screen with F)' % out_base)
if not quick: print('  Text : packets.txt, manifest.json')
PYEOF

exec python3 -I -c "$PY_CODE" "$INPUT" "$OUT_DIR" "$((10#$CHUNK))" "$ECL" "$((10#$QRVER))" "$((10#$MODSIZE))" \
    "$((10#$GIFMOD))" "$((10#$BORDER))" "$FORMATS" "$((10#$DELAY))" "$ENC" "$((10#$KDFITER))" "$OUT_NAME" \
    "$PER" "$QUICK" "$PWFILE" "$SCRIPT_DIR"
