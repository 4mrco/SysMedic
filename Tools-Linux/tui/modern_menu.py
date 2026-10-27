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
    def __init__(self, dark=True):
        if dark:
            self.bg    = (22, 23, 27)
            self.panel = (33, 36, 42)
            self.bar   = (47, 53, 63)
            self.fg    = (215, 218, 224)
            self.mut   = (130, 136, 148)
            self.acc   = (90, 160, 214)
            self.accf  = (10, 12, 16)
            self.selbg = (56, 88, 128)
        else:
            self.bg    = (247, 247, 249)
            self.panel = (230, 231, 235)
            self.bar   = (214, 216, 221)
            self.fg    = (40, 42, 48)
            self.mut   = (122, 126, 134)
            self.acc   = (48, 122, 218)
            self.accf  = (255, 255, 255)
            self.selbg = (164, 199, 242)

class Screen:
    def __init__(self):
        self.fd = 0
        self._old = None
        self._in_raw = False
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
    def __init__(self, scr, pal, title, items):
        self.scr = scr
        self.p = pal
        self.title = title
        self.items = items
        self.sel = 0

    def render(self):
        p, s = self.p, self.scr
        s.update_size()
        w = max(s.w, 40)
        out = [RESET, bg(p.bg), CSI + "2J" + CSI + "H"]
        out.append(CSI + "1;1H" + BOLD + fg(p.fg) + " " + self.title)
        out.append(CSI + "2;1H" + DIM + fg(p.mut) + "  " + "↑/↓ navegar · Enter selecionar · clique do mouse · q/Esc sair")
        top = 4
        for i, (label, _v) in enumerate(self.items):
            row = top + i
            num_str = f"{i+1:2d}" if (i + 1) < len(self.items) else " 0"
            text = f"  {num_str}. {label}"
            text = text[:w - 1]
            pad = " " * max(0, w - len(text) - 1)
            if i == self.sel:
                out.append(f"{CSI}{row};1H" + bg(p.acc) + fg(p.accf) + BOLD + text + pad)
            else:
                out.append(f"{CSI}{row};1H" + bg(p.bg) + fg(p.fg) + text + pad)
        out.append(RESET + bg(p.bg))
        sys.stdout.write("".join(out))
        sys.stdout.flush()

    def loop(self):
        s = self.scr
        self.render()
        top = 4
        num_buf = ""
        last_num_time = 0
        while True:
            t, v = s.readkey(0.3)
            if t == "idle":
                continue
            if t == "key":
                if v in ("q", "esc", "ctrl-c"):
                    return None
                if v == "up":
                    self.sel = (self.sel - 1) % len(self.items)
                    self.render()
                elif v == "down":
                    self.sel = (self.sel + 1) % len(self.items)
                    self.render()
                elif v == "enter":
                    return self.items[self.sel][1]
                elif isinstance(v, str) and v.isdigit():
                    num = int(v)
                    if 1 <= num <= len(self.items):
                        self.sel = num - 1
                        self.render()
                        return self.items[self.sel][1]
                    elif num == 0:
                        self.sel = len(self.items) - 1
                        self.render()
                        return self.items[self.sel][1]
            elif t == "mouse":
                btn, _x, y, press = v
                if btn == 0 and press:
                    idx = y - top
                    if 0 <= idx < len(self.items):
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
            t, v = s.readkey(0.3)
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
        self.p = Palette(dark=True)
        self.items = []
        signal.signal(signal.SIGWINCH, lambda _sig, _fr: self.scr.update_size())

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
            if not name or name.startswith(("loop", "zram", "ram", "fd")):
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
            return ["bash", os.path.join(self.base, "scripts", "disk-benchmark.sh"), "."]
        else:
            return ["bash", os.path.join(self.base, "tools", "KDiskMark", "run.sh")]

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
                    cmd = ["bash", os.path.join(tools, "ncdu", "run.sh"), "."]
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
                try:
                    ret = subprocess.call(cmd)
                except KeyboardInterrupt:
                    pass

                # Pause before returning to menu (always pause if error occurred, or for standard text diagnostic tools)
                if ret != 0 or (opt not in ("CPUX", "NCDU") and not (opt == "BENCH" and cmd and "KDiskMark" in str(cmd))):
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
