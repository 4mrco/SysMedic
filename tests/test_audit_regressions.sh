#!/usr/bin/env bash
# test_audit_regressions.sh — Non-destructive regression suite for M-01..M-08 and B-01..B-03

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d /tmp/sysmedic_test.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

ok()   { PASS=$(( PASS + 1 )); printf '  [PASS] %s\n' "$1"; }
fail() { FAIL=$(( FAIL + 1 )); printf '  [FAIL] %s\n' "$1" >&2; }

echo "=== SysMedic Non-Destructive Regression Suite ==="

# ---------------------------------------------------------------------------
# 1. M-01 & B-03: modern_menu.py 2-digit shortcuts, submenu numbering, dead code, SYSMEDIC_NO_PAUSE
# ---------------------------------------------------------------------------
if python3 - "$ROOT/Tools-Linux/tui/modern_menu.py" <<'PY'; then
import importlib.util, io, sys, contextlib
path = sys.argv[1]
spec = importlib.util.spec_from_file_location("modern_menu", path)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

# Dead palette attributes removed
pal = mod.Palette()
for dead in ("panel", "bar", "selbg"):
    assert not hasattr(pal, dead), f"Dead Palette attr {dead} still present"

class DummyScr:
    w, h = 80, 12
    resized = False
    def update_size(self): pass

with contextlib.redirect_stdout(io.StringIO()):
    items_main = [(f"Opt {i}", f"K{i}") for i in range(1, 15)] + [("Sair", "EXIT")]
    m = mod.Menu(DummyScr(), pal, "Main", items_main)
    assert m.has_exit is True and m.max_num == 14

    # Single-digit '1' waits for 2nd digit
    assert m.handle_digit("1", 10.0) is None
    assert m.num_buf == "1"
    # '1' + '0' -> K10 immediately
    assert m.handle_digit("0", 10.1) == "K10"
    assert m.num_buf == ""
    # '1' + '3' -> K13 immediately
    assert m.handle_digit("1", 11.0) is None
    assert m.handle_digit("3", 11.1) == "K13"
    # '1' + '4' -> K14 immediately
    assert m.handle_digit("1", 12.0) is None
    assert m.handle_digit("4", 12.1) == "K14"
    # '1' + timeout -> K1
    assert m.handle_digit("1", 13.0) is None
    assert m.check_num_timeout(13.5) == "K1"
    # '2' -> immediate K2
    assert m.handle_digit("2", 14.0) == "K2"
    # '0' -> immediate EXIT
    assert m.handle_digit("0", 15.0) == "EXIT"

    # Submenu without EXIT has max_num == len(items)
    sub = mod.Menu(DummyScr(), pal, "Sub", [("A", "a"), ("B", "b"), ("C", "c"), ("D", "d")])
    assert sub.has_exit is False and sub.max_num == 4
    assert sub.handle_digit("4", 16.0) == "d"
PY
  ok "M-01 & B-03: modern_menu.py 2-digit shortcuts (10-14), submenu numbering & Palette cleanup"
else
  fail "M-01 & B-03: modern_menu.py unit test"
fi

# SYSMEDIC_NO_PAUSE=1 skips pause_prompt
if SYSMEDIC_NO_PAUSE=1 bash -c "source '$ROOT/Tools-Linux/scripts/helpers.sh'; pause_prompt" </dev/null; then
  ok "M-01: SYSMEDIC_NO_PAUSE=1 skips pause_prompt"
else
  fail "M-01: SYSMEDIC_NO_PAUSE=1"
fi

# ---------------------------------------------------------------------------
# 2. M-02 & B-02: diag-info.sh -o sync flush, dmidecode no-dup + LPDDR, UTF-8 alignment
# ---------------------------------------------------------------------------
MOCK_M02="$TMP/mock_m02"
mkdir -p "$MOCK_M02"
cat > "$MOCK_M02/dmidecode" <<'EOF'
#!/usr/bin/env bash
cat <<'DMI'
Handle 0x0010, DMI type 17, 92 bytes
Memory Device
	Total Width: 64 bits
	Size: 8 GB
	Locator: DIMM_A1
	Type: DDR4
	Speed: 3200 MT/s
	Configured Memory Speed: 3200 MT/s

Handle 0x0011, DMI type 17, 92 bytes
Memory Device
	Total Width: 64 bits
	Size: No Module Installed
	Locator: DIMM_B1
	Type: Unknown
	Speed: Unknown

Handle 0x0012, DMI type 17, 92 bytes
Memory Device
	Total Width: 32 bits
	Size: 16 GB
	Locator: Controller0-ChannelA
	Type: LPDDR5
	Speed: 6400 MT/s
	Configured Memory Speed: 6400 MT/s
DMI
EOF
cat > "$MOCK_M02/sudo" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "-n" ] && [ "${2:-}" = "true" ]; then exit 0; fi
if [ "${1:-}" = "-n" ]; then shift; fi
exec "$@"
EOF
chmod +x "$MOCK_M02/dmidecode" "$MOCK_M02/sudo"

DIAG_OUT="$TMP/diag_info_out.txt"
PATH="$MOCK_M02:$PATH" bash "$ROOT/Tools-Linux/scripts/diag-info.sh" -o "$DIAG_OUT" >/dev/null </dev/null
if [ -s "$DIAG_OUT" ] \
  && [ "$(grep -c 'DIMM_A1:' "$DIAG_OUT")" -eq 1 ] \
  && [ "$(grep -c 'LPDDR5' "$DIAG_OUT")" -eq 1 ] \
  && ! grep -q 'DIMM_B1:' "$DIAG_OUT"; then
  ok "M-02: diag-info.sh -o synchronous flush, single slot per DIMM, LPDDR5 included"
else
  fail "M-02: diag-info.sh -o / dmidecode parsing"
fi

# Check UTF-8 alignment of accented labels in diag-info output
if python3 - "$DIAG_OUT" <<'PY'; then
import sys
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
cols = set()
for ln in lines:
    for lbl in ("Fabricante:", "Placa-Mãe:", "Versão da BIOS:", "Modelo:", "Núcleos/Threads:", "Freq. Máxima:"):
        if ln.startswith("  " + lbl):
            rest = ln[2 + len(lbl):]
            val_idx = 2 + len(lbl) + (len(rest) - len(rest.lstrip(" ")))
            cols.add(val_idx)
assert len(cols) == 1, f"Misaligned value columns: {cols}"
PY
  ok "B-02: diag-info.sh UTF-8 column alignment"
else
  fail "B-02: diag-info.sh UTF-8 column alignment"
fi

# ---------------------------------------------------------------------------
# 3. M-03: disk-benchmark.sh fio --direct=1 -> --direct=0 fallback
# ---------------------------------------------------------------------------
MOCK_M03="$TMP/mock_m03"
TARGET_M03="$TMP/target_m03"
mkdir -p "$MOCK_M03" "$TARGET_M03"
cat > "$MOCK_M03/fio" <<'EOF'
#!/usr/bin/env bash
if printf '%s\n' "$*" | grep -q -- '--direct=1'; then
  echo "fio: O_DIRECT not supported" >&2
  exit 1
fi
echo "3;fio-3.36;seq_write;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;102400;0"
echo "3;fio-3.36;seq_read;0;0;0;204800;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0"
EOF
cat > "$MOCK_M03/findmnt" <<EOF
#!/usr/bin/env bash
# Simula volume distinto para TARGET_M03 em runners onde /tmp e o repo dividem '/'
target=""
for arg in "\$@"; do target="\$arg"; done
case "\$target" in
  "$TARGET_M03"*) echo "/mnt/mock_target" ;;
  *) echo "/" ;;
esac
EOF
cat > "$MOCK_M03/df" <<EOF
#!/usr/bin/env bash
target=""
for arg in "\$@"; do target="\$arg"; done
echo "Filesystem 1024-blocks Used Available Capacity Mounted on"
case "\$target" in
  "$TARGET_M03"*) echo "/dev/mock_target 1000000 100000 900000 10% /mnt/mock_target" ;;
  *) echo "/dev/mock_root 1000000 100000 900000 10% /" ;;
esac
EOF
chmod +x "$MOCK_M03/fio" "$MOCK_M03/findmnt" "$MOCK_M03/df"

BENCH_OUT="$(PATH="$MOCK_M03:$PATH" bash "$ROOT/Tools-Linux/scripts/disk-benchmark.sh" "$TARGET_M03" 2>&1 </dev/null)"
if printf '%s\n' "$BENCH_OUT" | grep -q 'O_DIRECT não suportado' \
  && printf '%s\n' "$BENCH_OUT" | grep -q '100.00 MB/s' \
  && printf '%s\n' "$BENCH_OUT" | grep -q '200.00 MB/s'; then
  ok "M-03: disk-benchmark.sh fio --direct=1 fallback to --direct=0"
else
  fail "M-03: disk-benchmark.sh fio fallback"
fi

# ---------------------------------------------------------------------------
# 4. M-04: list_disks safe parsing (no eval) & smartctl-disk.sh single elevation
# ---------------------------------------------------------------------------
MOCK_M04="$TMP/mock_m04"
mkdir -p "$MOCK_M04"
cat > "$MOCK_M04/lsblk" <<EOF
#!/usr/bin/env bash
cat <<'OUT'
NAME="sda" SIZE="500G" MODEL="Samsung \$(touch $TMP/pwned) Evo" TRAN="usb"
NAME="sr0" SIZE="1024M" MODEL="DVD-ROM" TRAN="sata"
NAME="mmcblk0boot0" SIZE="4M" MODEL="eMMC" TRAN="mmc"
NAME="nvme0n1" SIZE="256G" MODEL="WD Black" TRAN="nvme"
OUT
EOF
chmod +x "$MOCK_M04/lsblk"

LIST_OUT="$(PATH="$MOCK_M04:$PATH" bash -c "source '$ROOT/Tools-Linux/scripts/helpers.sh'; list_disks")"
if [ ! -e "$TMP/pwned" ] \
  && ! printf '%s\n' "$LIST_OUT" | grep -qE '^(sr0|mmcblk0boot0)\b' \
  && printf '%s\n' "$LIST_OUT" | grep -q '^sda' \
  && printf '%s\n' "$LIST_OUT" | grep -q '^nvme0n1'; then
  ok "M-04: list_disks safe parser (no eval, filters sr0 and mmcblk0boot0)"
else
  fail "M-04: list_disks safe parser"
fi

# Single elevation in smartctl-disk.sh even with USB bridge fallback
COUNT_FILE="$TMP/elev_count"
echo "0" > "$COUNT_FILE"
cat > "$MOCK_M04/sudo" <<EOF
#!/usr/bin/env bash
if [ "\${1:-}" = "-n" ] && [ "\${2:-}" = "true" ]; then
  exit 0
fi
if [ "\${1:-}" = "-n" ]; then
  shift
fi
c=\$(cat "$COUNT_FILE")
echo \$(( c + 1 )) > "$COUNT_FILE"
exec "\$@"
EOF
cat > "$MOCK_M04/smartctl_mock" <<'EOF'
#!/usr/bin/env bash
if ! printf '%s\n' "$*" | grep -q -- '-d sntjmicron'; then
  echo "Unknown USB bridge [0x152d:0x0583]"
  exit 2
fi
cat <<'SM'
Model Number:                       NVMe SSD Bridge
Transport protocol:                 NVMe
SMART Health Status:                OK
Temperature:                        38 Celsius
Percentage Used:                    2%
SM
EOF
chmod +x "$MOCK_M04/sudo" "$MOCK_M04/smartctl_mock"

# Use /dev/null as fake block device check bypass? smartctl-disk checks [ -b "$DEV" ], so test via existing block device if any, else skip [ -b ] check
FIRST_BLK="$(lsblk -dn -o NAME 2>/dev/null | head -n 1 || true)"
if [ -n "$FIRST_BLK" ] && [ -b "/dev/$FIRST_BLK" ]; then
  SMART_MOCK_OUT="$(PATH="$MOCK_M04:$PATH" bash -c '
    source "'"$ROOT"'/Tools-Linux/scripts/helpers.sh"
    # Override BIN via wrapper script copy in TMP
  ' 2>/dev/null || true)"
  mkdir -p "$TMP/smart_wrap/tools/SmartCtl" "$TMP/smart_wrap/scripts"
  cp "$ROOT/Tools-Linux/scripts/smartctl-disk.sh" "$TMP/smart_wrap/scripts/"
  cp "$ROOT/Tools-Linux/scripts/helpers.sh" "$TMP/smart_wrap/scripts/"
  cp "$ROOT/Tools-Linux/scripts/runner.sh" "$TMP/smart_wrap/scripts/"
  cp "$MOCK_M04/smartctl_mock" "$TMP/smart_wrap/tools/SmartCtl/smartctl"
  chmod +x "$TMP/smart_wrap/tools/SmartCtl/smartctl"
  SMART_TEST_OUT="$(PATH="$MOCK_M04:$PATH" bash "$TMP/smart_wrap/scripts/smartctl-disk.sh" "/dev/$FIRST_BLK" 2>&1 </dev/null)"
  ELEV_COUNT="$(cat "$COUNT_FILE")"
  if [ "$ELEV_COUNT" -eq 1 ] && printf '%s\n' "$SMART_TEST_OUT" | grep -q 'sntjmicron' && printf '%s\n' "$SMART_TEST_OUT" | grep -q 'APROVADO'; then
    ok "M-04: smartctl-disk.sh single elevation (count=$ELEV_COUNT) + sntjmicron NVMe-USB bridge"
  else
    fail "M-04: smartctl-disk.sh elevation count=$ELEV_COUNT"
  fi
fi

# ---------------------------------------------------------------------------
# 5. M-05: diag-stress.sh invalid component + clean grandchild termination
# ---------------------------------------------------------------------------
if ! bash "$ROOT/Tools-Linux/scripts/diag-stress.sh" invalido 5 >/dev/null 2>&1 </dev/null; then
  ok "M-05: diag-stress.sh rejects invalid component with non-zero exit"
else
  fail "M-05: diag-stress.sh accepted invalid component"
fi

# Verify diag-stress.sh mem worker tree terminates cleanly on SIGTERM
bash "$ROOT/Tools-Linux/scripts/diag-stress.sh" mem 5 >/dev/null 2>&1 </dev/null &
STRESS_PID=$!
sleep 0.6
kill -TERM "$STRESS_PID" 2>/dev/null || true
wait "$STRESS_PID" 2>/dev/null || true
sleep 0.2
if ! pgrep -P "$STRESS_PID" >/dev/null 2>&1; then
  ok "M-05: diag-stress.sh cleans up child/grandchild workers on SIGTERM"
else
  fail "M-05: diag-stress.sh left orphan workers"
fi

# ---------------------------------------------------------------------------
# 6. M-06: driver-check.sh & hw-errors.sh no false [OK] when logs unreadable
# ---------------------------------------------------------------------------
MOCK_M06="$TMP/mock_m06"
mkdir -p "$MOCK_M06"
cat > "$MOCK_M06/journalctl" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat > "$MOCK_M06/dmesg" <<'EOF'
#!/usr/bin/env bash
echo "dmesg: read kernel buffer failed: Operation not permitted" >&2
exit 1
EOF
cat > "$MOCK_M06/sudo" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat > "$MOCK_M06/lspci" <<'EOF'
#!/usr/bin/env bash
cat <<'PCI'
02:00.0 Network controller: Realtek RTL8821CE
	Kernel driver in use: rtw88_8821ce
	Kernel modules: rtw88_8821ce
04:00.5 Multimedia controller: AMD Audio Coprocessor (rev 01)
	Kernel modules: snd_pci_acp3x, snd_rn_pci_acp3x
05:00.0 Ethernet controller: Unknown NIC
PCI
EOF
chmod +x "$MOCK_M06"/*

HW_RC=0
HW_OUT="$(PATH="$MOCK_M06:$PATH" bash "$ROOT/Tools-Linux/scripts/hw-errors.sh" 2>&1 </dev/null)" || HW_RC=$?
if [ "$HW_RC" -eq 2 ] && printf '%s\n' "$HW_OUT" | grep -q 'NÃO TESTADO / SEM PERMISSÃO'; then
  ok "M-06: hw-errors.sh exits 2 with [NÃO TESTADO / SEM PERMISSÃO] when logs restricted"
else
  fail "M-06: hw-errors.sh rc=$HW_RC"
fi

DRV_RC=0
DRV_OUT="$(PATH="$MOCK_M06:$PATH" bash "$ROOT/Tools-Linux/scripts/driver-check.sh" 2>&1 </dev/null)" || DRV_RC=$?
if printf '%s\n' "$DRV_OUT" | grep -q '\[INATIVO / OPCIONAL\].*AMD Audio Coprocessor' \
  && printf '%s\n' "$DRV_OUT" | grep -q '\[SEM DRIVER\].*Unknown NIC' \
  && printf '%s\n' "$DRV_OUT" | grep -q 'NÃO TESTADO / SEM PERMISSÃO' \
  && ! printf '%s\n' "$DRV_OUT" | grep -q 'Nenhuma falha crítica de carregamento de firmware'; then
  ok "M-06: driver-check.sh distinguishes OPTIONAL vs MISSING PCI & avoids false firmware [OK]"
else
  fail "M-06: driver-check.sh output mismatch"
fi

# ---------------------------------------------------------------------------
# 7. M-07: battery-health.sh CMB0, macsmc-battery (FULL>DESIGN -> 0.0% wear), scope=Device ignored
# ---------------------------------------------------------------------------
PS_DIR="$TMP/power_supply"
mkdir -p "$PS_DIR/CMB0" "$PS_DIR/macsmc-battery" "$PS_DIR/hid-mouse"
echo "Battery" > "$PS_DIR/CMB0/type"
echo "System"  > "$PS_DIR/CMB0/scope"
echo "50000000" > "$PS_DIR/CMB0/energy_full_design"
echo "45000000" > "$PS_DIR/CMB0/energy_full"
echo "40000000" > "$PS_DIR/CMB0/energy_now"
echo "11400000" > "$PS_DIR/CMB0/voltage_now"
echo "10000000" > "$PS_DIR/CMB0/power_now"

echo "Battery" > "$PS_DIR/macsmc-battery/type"
echo "System"  > "$PS_DIR/macsmc-battery/scope"
echo "5000000" > "$PS_DIR/macsmc-battery/charge_full_design"
echo "5120000" > "$PS_DIR/macsmc-battery/charge_full"
echo "4800000" > "$PS_DIR/macsmc-battery/charge_now"

echo "Battery" > "$PS_DIR/hid-mouse/type"
echo "Device"  > "$PS_DIR/hid-mouse/scope"
echo "1000000" > "$PS_DIR/hid-mouse/energy_full_design"
echo "500000"  > "$PS_DIR/hid-mouse/energy_full"

BAT_OUT="$(SYSMEDIC_POWER_SUPPLY_DIR="$PS_DIR" LC_ALL=pt_BR.UTF-8 bash "$ROOT/Tools-Linux/scripts/battery-health.sh" 2>&1 </dev/null)"
if printf '%s\n' "$BAT_OUT" | grep -q 'CMB0' \
  && printf '%s\n' "$BAT_OUT" | grep -q 'macsmc-battery' \
  && printf '%s\n' "$BAT_OUT" | grep -q 'Desgaste: 0.0%' \
  && ! printf '%s\n' "$BAT_OUT" | grep -q 'hid-mouse' \
  && ! printf '%s\n' "$BAT_OUT" | grep -q 'Desgaste: -'; then
  ok "M-07: battery-health.sh supports CMB*/macsmc, clamps negative wear, ignores scope=Device"
else
  fail "M-07: battery-health.sh"
fi

# ---------------------------------------------------------------------------
# 8. B-01: hwmon.sh sysfs fallback resilience
# ---------------------------------------------------------------------------
if bash "$ROOT/Tools-Linux/scripts/hwmon.sh" >/dev/null </dev/null; then
  ok "B-01: hwmon.sh executes cleanly"
else
  fail "B-01: hwmon.sh"
fi

# ---------------------------------------------------------------------------
# 9. B-03: bootstrap.sh local copy does not copy __pycache__/*.pyc
# ---------------------------------------------------------------------------
BOOT_DST="$TMP/boot_install"
# Ensure a .pyc exists in source to verify exclusion
python3 -m py_compile "$ROOT/Tools-Linux/tui/modern_menu.py"
bash "$ROOT/bootstrap.sh" --dir "$BOOT_DST" --skip-tools >/dev/null </dev/null
if [ -f "$BOOT_DST/Tools-Linux/tui/modern_menu.py" ] \
  && [ -z "$(find "$BOOT_DST/Tools-Linux" -name '*.pyc' -o -name '__pycache__')" ]; then
  ok "B-03: bootstrap.sh excludes __pycache__ and .pyc artifacts"
else
  fail "B-03: bootstrap.sh copied .pyc or __pycache__"
fi

# ---------------------------------------------------------------------------
# 10. M-08: Syntax, line endings, ASCII (.bat), YAML, Desktop Entry
# ---------------------------------------------------------------------------
HYGIENE_OK=1
while IFS= read -r -d '' sh_file; do
  if ! bash -n "$sh_file"; then
    fail "bash -n $sh_file"
    HYGIENE_OK=0
  fi
done < <(find "$ROOT" -maxdepth 4 -path "$ROOT/.git" -prune -o -type f -name '*.sh' -print0)

python3 -m py_compile "$ROOT/Tools-Linux/tui/modern_menu.py" || HYGIENE_OK=0

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "$ROOT/Diagnostico.desktop" || HYGIENE_OK=0
fi

python3 - "$ROOT" <<'PY' || HYGIENE_OK=0
import pathlib, sys, yaml
root = pathlib.Path(sys.argv[1])
for p in sorted((root / ".github" / "workflows").glob("*.yml")):
    yaml.safe_load(p.read_text(encoding="utf-8"))

for p in sorted(root.rglob("*")):
    if not p.is_file() or ".git" in p.parts:
        continue
    data = p.read_bytes()
    if p.suffix in (".sh", ".py", ".desktop", ".yml"):
        assert b"\r" not in data, f"{p}: CR found"
    elif p.suffix == ".bat":
        assert b"\r\n" in data and b"\n" not in data.replace(b"\r\n", b""), f"{p}: missing CRLF"
        assert data.isascii(), f"{p}: non-ASCII in .bat"
    elif p.suffix == ".ps1":
        assert b"\r\n" in data and b"\n" not in data.replace(b"\r\n", b""), f"{p}: missing CRLF"
PY

if [ "$HYGIENE_OK" -eq 1 ]; then
  ok "M-08: bash -n, py_compile, CRLF/LF/ASCII, YAML & desktop-file-validate"
fi

echo "-------------------------------------------------"
echo "Summary: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
