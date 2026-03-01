# RK3588 rkaiq_3A_server Crash Report (ROCK 5B+)

## 1) 中文摘要

- 设备: ROCK 5B+
- 系统: Debian 12 (bookworm), kernel `6.1.84-8-rk2410`
- `camera-engine-rkaiq` 在 `6.9.0-rk3588` 和 `6.8.0-rk3588` 均复现:
  - `rkaiq_3A.service` 启动后很快变为 `inactive (dead)`
  - `/usr/bin/rkaiq_3A_server` 直接运行返回 `EXIT:139` (SIGSEGV)
  - `gdb` 显示崩溃在 `/lib/librkaiq.so` 的 `rk_aiq_uapi_sysctl_init()`
- 额外现象: IMX415 预览链路可运行（`imx415_test.sh -m preview` 可进入 PLAYING），说明采集链路可用，但 3A daemon 崩溃。

## 2) English Summary

- Board: ROCK 5B+
- OS: Debian 12 (bookworm), kernel `6.1.84-8-rk2410`
- Reproduced on both `camera-engine-rkaiq 6.9.0-rk3588` and `6.8.0-rk3588`:
  - `rkaiq_3A.service` becomes `inactive (dead)` shortly after start
  - Running `/usr/bin/rkaiq_3A_server` directly exits with `EXIT:139` (SIGSEGV)
  - `gdb` backtrace points to `rk_aiq_uapi_sysctl_init()` in `/lib/librkaiq.so`
- Additional observation: IMX415 preview pipeline can run, so video capture path works while the 3A daemon crashes.

## 3) Environment

- Timestamp: `2026-02-28T18:01:55+08:00`
- `uname -a`:
  - `Linux rock-5b-plus 6.1.84-8-rk2410 #8 SMP Thu Oct 16 07:07:35 UTC 2025 aarch64 GNU/Linux`
- `/etc/os-release`:
  - `Debian GNU/Linux 12 (bookworm)`
- Package versions:
  - `camera-engine-rkaiq 6.8.0-rk3588`
  - `rockchip-iqfiles-rk3588 0.2.6`
  - `linux-image-6.1.84-8-rk2410 6.1.84-8`
  - `linux-image-rock-5b-plus 6.1.84-8`

## 4) Service Definition

`/lib/systemd/system/rkaiq_3A.service`:

```ini
[Service]
Type=forking
ExecStart=/etc/init.d/rkaiq_3A.sh start
ExecStop=/etc/init.d/rkaiq_3A.sh stop
```

`Type=forking` implies service should keep a child process alive; current `inactive (dead)` is not expected normal behavior.

## 5) Reproduction Steps

```bash
sudo systemctl restart rkaiq_3A.service
systemctl is-active rkaiq_3A.service
pgrep -af rkaiq_3A_server || true

/usr/bin/rkaiq_3A_server
echo $?
```

Optional verification:

```bash
gdb -batch -ex run -ex bt --args /usr/bin/rkaiq_3A_server
```

## 6) Expected vs Actual

- Expected:
  - `rkaiq_3A.service` stays active
  - `rkaiq_3A_server` remains running
  - `rkaiq_tool_server` can connect to AIQ domain socket
- Actual:
  - service quickly goes `inactive (dead)`
  - no persistent `rkaiq_3A_server` process
  - direct run crashes with SIGSEGV

## 7) Key Logs

### 7.1 `systemctl status rkaiq_3A.service` (excerpt)

```text
Loaded: loaded (/lib/systemd/system/rkaiq_3A.service; enabled; preset: enabled)
Active: inactive (dead)
Process: ExecStart=/etc/init.d/rkaiq_3A.sh start (code=exited, status=0/SUCCESS)
```

### 7.2 direct run (excerpt)

```text
Cound not find rkisp dev names, skipped /dev/media0
ERR: Bad media topology for: /dev/media0
...
ERR: Bad media topology for: /dev/media15
Segmentation fault
EXIT:139
```

### 7.3 gdb backtrace (excerpt)

```text
Thread 3 "rkaiq_3A_server" received signal SIGSEGV, Segmentation fault.
0x0000fffff7e06c98 in rk_aiq_uapi_sysctl_init () from /lib/librkaiq.so
#0  rk_aiq_uapi_sysctl_init () from /lib/librkaiq.so
#1  engine_thread(void*) ()
```

### 7.4 journal excerpt from user console (previous run)

```text
ERR: Bad media topology for: /dev/media4
...
rkaiq_3A.sh: rkaiq_3A_server: no process found
systemd[1]: rkaiq_3A.service: Deactivated successfully.
```

## 8) Additional Observation

- `timeout 20 /home/radxa/imx415_test.sh -m preview` can enter GStreamer PLAYING state and stream frames.
- This suggests capture path is functional, but 3A daemon path crashes in `librkaiq`.

## 9) Request

- Please help provide:
  1. A fixed `camera-engine-rkaiq` build compatible with kernel `6.1.84-8-rk2410` on RK3588.
  2. Or guidance for a known-good package/kernel/DTB matrix for ROCK 5B+ + IMX415.
  3. If this is a known multi-ISP topology issue, any workaround to restrict/init only valid media nodes.
