#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
modern_menu.py — Modern, dependency-free TUI menu for Tools-Linux.

Features:
  * Safe terminal state restoration (via atexit & try-finally)
  * Window resize (SIGWINCH) dynamic updating
  * Explicit pause after command completion (results never vanish)
  * Dark/light palette aware
  * Keyboard (Arrows, Numbers, Enter) + Mouse support
  * Complete diagnostic suite (RAM, Battery, Network, Drivers, Crash logs, Laudo)
"""

import os
import sys
import re
import time
import signal
import atexit
import termios
import tty
import select
import struct
import fcntl
import subprocess
from math import floor

ESC = "\x1b"
CSI = ESC + "["

TC = "truecolor" in os.environ.get("COLORTERM", "").lower() or \
     "24bit" in os.environ.get("COLORTERM", "").lower()

def fg(rgb):
    r, g, b = rgb
    return f"{CSI}38;2;{r};{g};{b}m" if TC else f"{CSI}38;5;{floor(16+36*(r/85 if r<225 else 5)+6*(g/85 if g<225 else 5)+(b/85 if b<225 else 5))}m"

def bg(rgb):
    r, g, b = rgb
    return f"{CSI}48;2;{r};{g};{b}m" if TC else f"{CSI}48;5;{floor(16+36*(r/85 if r<225 else 5)+6*(g/85 if g<225 else 5)+(b/85 if b<225 else 5))}m"

RESET = CSI + "0m"
BOLD = CSI + "1m"
DIM = CSI + "2m"

class Palette:
    def __init__(self):
        self.bg   = (22, 23, 27)
        self.fg   = (215, 218, 224)
        self.mut  = (130, 136, 148)
        self.acc  = (90, 160, 214)
        self.accf = (10, 12, 16)

class Screen:
    def __init__(self):
        self.fd = 0
        self._old = None
        self._in_raw = False
        self.resized = False
        self.update_size()
        atexit.register(self.leave)

    def update_size(self):
        try:
            h, w, _, _ = struct.unpack("HHHH", fcntl.ioctl(1, 0x5413, b"\0" * 8))
            self.w, self.h = w, h
        except Exception:
            self.w, self.h = 80, 24

    def enter(self):
        if self._in_raw:
            return
        try:
            self._old = termios.tcgetattr(self.fd)
            tty.setraw(self.fd)
            self._in_raw = True
            seq = CSI + "?1049h" + CSI + "?1000h" + CSI + "?1006h" + CSI + "?25l"
            sys.stdout.write(seq)
            sys.stdout.flush()
        except Exception:
            pass

    def leave(self):
        if not self._in_raw and self._old is None:
            return
        try:
            sys.stdout.write(CSI + "?1049l" + CSI + "?1000l" + CSI + "?1006l"
                             + CSI + "?25h" + CSI + "0m" + CSI + "2J" + CSI + "H")
            sys.stdout.flush()
            if self._old is not None:
                termios.tcsetattr(self.fd, termios.TCSADRAIN, self._old)
                self._old = None
            self._in_raw = False
        except Exception:
            pass

    def readkey(self, timeout=0.3):
        try:
            r, _, _ = select.select([self.fd], [], [], timeout)
            if not r:
                return ("idle", None)
            data = os.read(self.fd, 64)
        except Exception:
            return ("idle", None)
        if not data:
            return ("idle", None)
        b = data[0]
        if b == 0x1B:
            if len(data) < 2:
                try:
                    r2, _, _ = select.select([self.fd], [], [], 0.05)
                    if r2:
                        data += os.read(self.fd, 64)
                except Exception:
                    pass
            if len(data) >= 2 and data[1] == ord("["):
                seq = data[1:]
                m = re.match(rb"\[<(\d+);(\d+);(\d+)([Mm])", seq)
                if m:
                    press = m.group(4) == b"M"
                    return ("mouse", int(m.group(1)), int(m.group(2)), int(m.group(3)), press)
                am = re.match(rb"\[([ABCD])", seq)
                if am:
                    return ("key", {"A": "up", "B": "down", "C": "right", "D": "left"}[am.group(1).decode()])
                return ("key", seq)
            return ("key", "esc")
        if b in (10, 13):
            return ("key", "enter")
        if b == 9:
            return ("key", "tab")
        if b == 127:
            return ("key", "backspace")
        if b == 3:
            return ("key", "ctrl-c")
        if b == 32:
            return ("key", "space")
        s = data.decode(errors="ignore")
        if s:
            return ("key", s[0].lower())
        return ("key", s)

class Menu:
    NUM_TIMEOUT = 0.45

    def __init__(self, scr, pal, title, items):
        self.scr = scr
        self.p = pal
        self.title = title
        self.items = items
        self.sel = 0
        self.scroll = 0
        self.num_buf = ""
        self.last_num_time = 0.0
        self.has_exit = bool(items and items[-1][1] == "EXIT")
        self.max_num = (len(items) - 1) if self.has_exit else len(items)

    def _clamp_scroll(self, visible):
        if self.sel < self.scroll:
            self.scroll = self.sel
        elif self.sel >= self.scroll + visible:
            self.scroll = self.sel - visible + 1
        max_scroll = max(0, len(self.items) - visible)
        self.scroll = max(0, min(self.scroll, max_scroll))

    def render(self):
        p, s = self.p, self.scr
        s.update_size()
        w = max(s.w, 40)
        h = max(s.h, 8)
        top = 4
        visible = max(1, h - top - 1)
        self._clamp_scroll(visible)

        out = [RESET, bg(p.bg), CSI + "2J" + CSI + "H"]
        out.append(CSI + "1;1H" + BOLD + fg(p.fg) + " " + self.title[:w - 2])
        out.append(CSI + "2;1H" + DIM + fg(p.mut) + "  " + "↑/↓ navegar · números/Enter selecionar · mouse · q/Esc sair"[:w - 3])

        end_idx = min(len(self.items), self.scroll + visible)
        for row_off, i in enumerate(range(self.scroll, end_idx)):
            label, _v = self.items[i]
            row = top + row_off
            is_exit = self.has_exit and (i == len(self.items) - 1)
            num_str = " 0" if is_exit else f"{i + 1:2d}"
            text = f"  {num_str}. {label}"
            text = text[:w - 1]
            pad = " " * max(0, w - len(text) - 1)
            if i == self.sel:
                out.append(f"{CSI}{row};1H" + bg(p.acc) + fg(p.accf) + BOLD + text + pad)
            else:
                out.append(f"{CSI}{row};1H" + bg(p.bg) + fg(p.fg) + text + pad)

        hints = []
        if self.scroll > 0:
            hints.append("▲ mais acima")
        if end_idx < len(self.items):
            hints.append("▼ mais abaixo")
        if self.num_buf:
            hints.append(f"Atalho: {self.num_buf}_ (2º dígito ou Enter)")
        status_line = "  " + " · ".join(hints) if hints else ""
        out.append(f"{CSI}{h};1H" + bg(p.bg) + DIM + fg(p.mut) + status_line[:w - 1])
        out.append(RESET + bg(p.bg))
        sys.stdout.write("".join(out))
        sys.stdout.flush()

    def handle_digit(self, digit, now):
        if self.max_num <= 0:
            return None
        if not self.num_buf and digit == "0" and self.has_exit:
            self.sel = len(self.items) - 1
            self.render()
            return self.items[self.sel][1]

        cand = self.num_buf + digit
        val = int(cand)
        if 1 <= val <= self.max_num:
            if val * 10 <= self.max_num:
                self.num_buf = cand
                self.last_num_time = now
                self.sel = val - 1
                self.render()
                return None
            self.num_buf = ""
            self.sel = val - 1
            self.render()
            return self.items[self.sel][1]

        self.num_buf = ""
        dval = int(digit)
        if 1 <= dval <= self.max_num:
            return self.handle_digit(digit, now)
        self.render()
        return None

    def check_num_timeout(self, now):
        if self.num_buf and (now - self.last_num_time) >= self.NUM_TIMEOUT:
            val = int(self.num_buf)
            self.num_buf = ""
            if 1 <= val <= self.max_num:
                self.sel = val - 1
                self.render()
                return self.items[self.sel][1]
            self.render()
        return None

    def loop(self):
        s = self.scr
        self.render()
        top = 4
        while True:
            poll_timeout = 0.08 if self.num_buf else 0.3
            ev = s.readkey(poll_timeout)
            t, v = ev[0], ev[1]

            if s.resized:
                s.resized = False
                self.render()

            now = time.monotonic()
            timed_out = self.check_num_timeout(now)
            if timed_out is not None:
                return timed_out

            if t == "idle":
                continue
            if t == "key":
                if v in ("q", "esc", "ctrl-c"):
                    self.num_buf = ""
                    return None
                if v == "up":
                    self.num_buf = ""
                    self.sel = (self.sel - 1) % len(self.items)
                    self.render()
                elif v == "down":
                    self.num_buf = ""
                    self.sel = (self.sel + 1) % len(self.items)
                    self.render()
                elif v == "backspace":
                    if self.num_buf:
                        self.num_buf = self.num_buf[:-1]
                        self.last_num_time = now
                        self.render()
                elif v == "enter":
                    if self.num_buf:
                        val = int(self.num_buf)
                        self.num_buf = ""
                        if 1 <= val <= self.max_num:
                            self.sel = val - 1
                    return self.items[self.sel][1]
                elif isinstance(v, str) and v.isdigit():
                    chosen = self.handle_digit(v, now)
                    if chosen is not None:
                        return chosen
            elif t == "mouse":
                btn, _x, y, press = ev[1], ev[2], ev[3], ev[4]
                if btn == 64 and press:
                    self.num_buf = ""
                    self.sel = max(0, self.sel - 1)
                    self.render()
                elif btn == 65 and press:
                    self.num_buf = ""
                    self.sel = min(len(self.items) - 1, self.sel + 1)
                    self.render()
                elif btn == 0 and press:
                    self.num_buf = ""
                    visible = max(1, max(s.h, 8) - top - 1)
                    row_off = y - top
                    idx = self.scroll + row_off
                    if 0 <= row_off < visible and 0 <= idx < len(self.items):
                        self.sel = idx
                        self.render()
                        return self.items[idx][1]

class InputBox:
    def __init__(self, scr, pal, title, default="", numeric=False):
        self.scr = scr
        self.p = pal
        self.title = title
        self.text = str(default)
        self.numeric = numeric

    def render(self):
        p, s = self.p, self.scr
        out = [RESET, bg(p.bg), CSI + "2J" + CSI + "H"]
        out.append(CSI + "3;1H" + BOLD + fg(p.fg) + " " + self.title)
        out.append(CSI + "5;1H" + fg(p.fg) + "   " + self.text + " ")
        out.append(CSI + "7;1H" + DIM + fg(p.mut) + "   Enter confirmar · Esc cancelar")
        out.append(RESET + bg(p.bg))
        sys.stdout.write("".join(out))
        sys.stdout.write(f"{CSI}5;{4 + len(self.text) + 1}H" + CSI + "?25h")
        sys.stdout.flush()

    def loop(self):
        self.render()
        s = self.scr
        while True:
            ev = s.readkey(0.3)
            t, v = ev[0], ev[1]
            if s.resized:
                s.resized = False
                self.render()
            if t == "idle":
                continue
            if t == "key":
                if v in ("esc", "ctrl-c"):
                    return None
                if v == "enter":
                    return self.text
                if v == "backspace":
                    self.text = self.text[:-1]
                    self.render()
                elif v == "space":
                    self.text += " "
                    self.render()
                elif isinstance(v, str) and len(v) == 1:
                    if not self.numeric or v.isdigit():
                        self.text += v
                        self.render()

class App:
    def __init__(self, base):
        self.base = os.path.abspath(base)
        self.scr = Screen()
        self.p = Palette()
        self.items = []
        signal.signal(signal.SIGWINCH, self._on_winch)

    def _on_winch(self, _sig, _fr):
        self.scr.update_size()
        self.scr.resized = True

    def build(self):
        self.items = [
            ("Inventário Geral de Hardware (CPU, RAM, Disks, Board, GPU)", "INFO"),
            ("Sensores em Tempo Real (Temperaturas, Ventoinhas, Voltagens)", "HW"),
            ("Saúde S.M.A.R.T. dos Discos (CrystalDiskInfo)",                "SMART"),
            ("Informações Avançadas de CPU — CPU-X (CPU-Z)",                "CPUX"),
            ("Teste de Velocidade de Disco (CrystalDiskMark)",              "BENCH"),
            ("Analisador Visual de Espaço em Disco — ncdu (WizTree)",       "NCDU"),
            ("Teste de Estresse Térmico & Estabilidade do Sistema",         "STRESS"),
            ("Teste de Integridade de Bits da Memória RAM (MemTest em OS)", "RAMTEST"),
            ("Diagnóstico de Saúde e Desgaste da Bateria (Laptops)",        "BATTERY"),
            ("Varredura de Falhas de Hardware e Registros de Crash (Logs)",  "HWERRORS"),
            ("Diagnóstico Rápido de Conectividade e Rede (Wi-Fi, DNS, Ping)","NETDIAG"),
            ("Verificação de Drivers Faltando ou em Conflito",              "DRIVERS"),
            ("Gerar Laudo Técnico Completo em 1 Clique (Salvar Laudo)",     "EXPORT"),
            ("Bootstrapper — Instalar no Sistema / Pendrive / Auditoria",    "BOOTSTRAP"),
        ]

    def disk_menu(self):
        try:
            out = subprocess.run(["lsblk", "-d", "-P", "-o", "NAME,SIZE,MODEL,TRAN"],
                                 capture_output=True, text=True).stdout
        except Exception:
            out = ""
        items = []
        for line in out.strip().splitlines():
            m = dict(re.findall(r'(\w+)="([^"]*)"', line))
            name = m.get("NAME", "")
            if not name or name.startswith(("loop", "zram", "ram", "fd", "sr")) or re.match(r"^mmcblk\d+boot\d+$", name):
                continue
            size = m.get("SIZE", "")
            model = m.get("MODEL", "Dispositivo Genérico")
            tran = m.get("TRAN", "interno")
            label = f"/dev/{name:<8}  ({size:<6})  {model:<22} [{tran}]"
            items.append((label, f"/dev/{name}"))
        if not items:
            items = [("(nenhum disco físico encontrado)", None)]
        sel = Menu(self.scr, self.p, "Selecione uma unidade para verificar saúde S.M.A.R.T.", items)
        return sel.loop()

    def stress_setup(self):
        m = Menu(self.scr, self.p, "Selecione o Componente para Estresse",
                 [("CPU Burn (Todos os núcleos)", "cpu"),
                  ("Memória RAM (Largura de banda e alocação)", "mem"),
                  ("Armazenamento I/O (Gravação/Leitura física)", "disk"),
                  ("Estresse Completo (CPU + RAM + Disco)", "all")])
        comp = m.loop()
        if comp is None:
            return None
        dur = InputBox(self.scr, self.p, "Duração do teste em segundos:", default="30", numeric=True).loop()
        if dur is None or not dur:
            return None
        return ["bash", os.path.join(self.base, "scripts", "diag-stress.sh"), comp, dur]

    def hw_setup(self):
        m = Menu(self.scr, self.p, "Sensores de Hardware (Equivalente HWMonitor)",
                 [("Monitoramento Contínuo (atualiza a cada 2s, 'q'/Ctrl+C para sair)", "-w"),
                  ("Captura Única (Instantâneo dos sensores)", "once")])
        v = m.loop()
        if v is None:
            return None
        return ["bash", os.path.join(self.base, "scripts", "hwmon.sh")] + (["-w"] if v == "-w" else [])

    def bench_setup(self):
        m = Menu(self.scr, self.p, "Benchmark de Velocidade de Disco",
                 [("Benchmark Rápido no Terminal (CLI - funciona em qualquer lugar)", "CLI"),
                  ("KDiskMark Interface Gráfica (requer ambiente de desktop)", "GUI")])
        v = m.loop()
        if v is None:
            return None
        if v == "CLI":
            return ["bash", os.path.join(self.base, "scripts", "disk-benchmark.sh")]
        else:
            return ["bash", os.path.join(self.base, "tools", "KDiskMark", "run.sh")]

    def ncdu_setup(self):
        target = InputBox(self.scr, self.p, "Diretório para analisar com ncdu:", default=".").loop()
        if target is None:
            return None
        return ["bash", os.path.join(self.base, "tools", "ncdu", "run.sh"), target.strip() or "."]

    def run(self):
        s = self.scr
        s.enter()
        try:
            while True:
                m = Menu(s, self.p, "SysMedic — Toolkit de Diagnóstico de Hardware (Linux)",
                         [(label, key) for label, key in self.items] + [("Sair do Programa", "EXIT")])
                opt = m.loop()
                if opt is None or opt == "EXIT":
                    break

                cmd = None
                b = self.base
                scripts = os.path.join(b, "scripts")
                tools = os.path.join(b, "tools")

                if opt == "INFO":
                    cmd = ["bash", os.path.join(scripts, "diag-info.sh")]
                elif opt == "HW":
                    cmd = self.hw_setup()
                elif opt == "SMART":
                    disk = self.disk_menu()
                    if disk:
                        cmd = ["bash", os.path.join(scripts, "smartctl-disk.sh"), disk]
                elif opt == "CPUX":
                    cmd = ["bash", os.path.join(tools, "CPU-X", "run.sh")]
                elif opt == "BENCH":
                    cmd = self.bench_setup()
                elif opt == "NCDU":
                    cmd = self.ncdu_setup()
                elif opt == "STRESS":
                    cmd = self.stress_setup()
                elif opt == "RAMTEST":
                    cmd = ["bash", os.path.join(scripts, "ram-test.sh")]
                elif opt == "BATTERY":
                    cmd = ["bash", os.path.join(scripts, "battery-health.sh")]
                elif opt == "HWERRORS":
                    cmd = ["bash", os.path.join(scripts, "hw-errors.sh")]
                elif opt == "NETDIAG":
                    cmd = ["bash", os.path.join(scripts, "net-diag.sh")]
                elif opt == "DRIVERS":
                    cmd = ["bash", os.path.join(scripts, "driver-check.sh")]
                elif opt == "EXPORT":
                    cmd = ["bash", os.path.join(scripts, "export-report.sh")]
                elif opt == "BOOTSTRAP":
                    boot = os.path.join(os.path.dirname(b), "bootstrap.sh")
                    cmd = ["bash", boot] if os.path.exists(boot) else ["bash", os.path.join(b, "setup.sh")]

                if not cmd:
                    continue

                # Run external tool
                s.leave()
                ret = 0
                child_env = os.environ.copy()
                child_env["SYSMEDIC_NO_PAUSE"] = "1"
                try:
                    ret = subprocess.call(cmd, env=child_env)
                except KeyboardInterrupt:
                    ret = 130

                # Pause before returning to menu (skip for interactive/live TUI tools exiting cleanly)
                is_live_hw = (opt == "HW" and "-w" in cmd and ret in (0, 130))
                is_gui_bench = (opt == "BENCH" and cmd and "KDiskMark" in str(cmd))
                if not is_live_hw and (ret != 0 or (opt not in ("CPUX", "NCDU") and not is_gui_bench)):
                    try:
                        input("\n  [Pressione Enter para voltar ao menu] ")
                    except Exception:
                        pass

                s.enter()
        finally:
            s.leave()
        return 0

def main():
    base = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    app = App(base)
    app.build()
    try:
        return app.run()
    except KeyboardInterrupt:
        return 0
    except Exception as e:
        sys.stderr.write(f"modern_menu error: {e}\n")
        return 1

if __name__ == "__main__":
    sys.exit(main())
