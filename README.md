<div align="center">

# Interrupt Affinity Utility

**A free interrupt affinity policy tool for Windows 10 and 11. Pick a device, pick its CPU cores.**

This open-source PowerShell script shows the interrupt affinity policy of your graphics card, network card, USB controllers and audio, and lets you pin their interrupts to the CPU cores you pick. It labels P-cores and E-cores and saves an undo file before every change. Nothing to install: [run one line](#quick-start).

On one Realtek network card we checked that the interrupt routine (ISR) [moves to the core you pick](#verify-watch-the-interrupts-move). The receive work that follows it (DPCs) stayed on the cores Windows networking (RSS) chose. The effect on FPS, input lag and stutter is not measured.

[![ci](https://img.shields.io/github/actions/workflow/status/vadyaravadim/interrupt-affinity-utility/ci.yml?label=ci&logo=powershell)](https://github.com/vadyaravadim/interrupt-affinity-utility/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Windows 10/11](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4?logo=windows)](https://www.microsoft.com/windows)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell&logoColor=white)](https://docs.microsoft.com/en-us/powershell/)
[![Latest release](https://img.shields.io/github/v/release/vadyaravadim/interrupt-affinity-utility)](https://github.com/vadyaravadim/interrupt-affinity-utility/releases)
[![PowerShell Gallery](https://img.shields.io/powershellgallery/v/interrupt-affinity-utility?logo=powershell&label=PS%20Gallery)](https://www.powershellgallery.com/packages/interrupt-affinity-utility)
[![GitHub Stars](https://img.shields.io/github/stars/vadyaravadim/interrupt-affinity-utility?style=social)](https://github.com/vadyaravadim/interrupt-affinity-utility/stargazers)

**Part of the [RigPolice Latency Toolbox](https://rigpolice.com/system/latency-toolbox/?utm_source=github&utm_medium=readme&utm_campaign=interrupt-affinity-utility) — check your mouse's real polling rate after the change with the free [Polling Rate Test](https://rigpolice.com/mouse/tests/polling-rate-test/?utm_source=github&utm_medium=readme&utm_campaign=interrupt-affinity-utility)**

If it works for you, a ⭐ helps others find it.

</div>

---

![Out-GridView device picker showing PCI devices (GPU, NIC, USB, audio) with their current interrupt affinity policy and assigned cores](assets/screenshot.png)

## Quick Start

**Easiest — one line, in any PowerShell** (it self-elevates):

```powershell
irm https://github.com/vadyaravadim/interrupt-affinity-utility/releases/latest/download/interrupt-affinity-utility.ps1 | iex
```

The script downloads itself to `%USERPROFILE%\interrupt-affinity-utility.ps1` (not a temp folder) on purpose: the `affinity_undo_*.reg` rollback files are written next to it and must survive automatic temp cleanup. An existing copy at that path that differs is kept as `.bak`. The `irm | iex` pipe itself takes no switches - run the saved copy instead, see [Optional switches](#optional-switches).

**Check it before it runs:** download `interrupt-affinity-utility.ps1` from the [latest release](https://github.com/vadyaravadim/interrupt-affinity-utility/releases/latest), verify it as [SECURITY.md](SECURITY.md#verifying-a-release) shows, then run that file with `powershell -ExecutionPolicy Bypass -File .\interrupt-affinity-utility.ps1`.

**From the PowerShell Gallery**, in PowerShell 7 (`pwsh`):

```powershell
Install-Script interrupt-affinity-utility
interrupt-affinity-utility           # then run it by name (open a NEW PowerShell window first, so the Scripts folder is on PATH)
interrupt-affinity-utility -ShowAll  # switches work directly: -ShowAll, -Reset, -Status
```

The script self-elevates. Update later with `Update-Script interrupt-affinity-utility`. Not in the Windows PowerShell 5.1 that comes with Windows: there `Install-Script` wants an admin console and the default execution policy blocks the installed script — use the one-liner instead.

**Or clone:**

```powershell
git clone https://github.com/vadyaravadim/interrupt-affinity-utility.git
cd interrupt-affinity-utility
.\Run.bat
```

**Or download the ZIP** (no PowerShell needed): click **Code ▸ Download ZIP** at the top of this page, unzip, then double-click **`Run.bat`**.

### Using the picker

However you launch it:

1. Click **Yes** on the UAC prompt (the script requests admin rights on its own).
2. In the first grid, `Ctrl`-click the devices you want, then click **OK**.
3. In the second grid, pick the CPU core that should handle their interrupts, then click **OK**. The grid accepts several cores with `Ctrl`-click, but [start with one](#which-cores-should-i-pick-on-a-hybrid-cpu-p-cores-vs-e-cores).
4. **Restart the device** (disable/enable in Device Manager) or reboot.

![Core picker grid listing logical CPUs labeled P-Core / E-Core with their physical core index](assets/cores.png)

### Optional switches

| Switch | Effect |
| --- | --- |
| `-ShowAll` | Show every PCI device with interrupt settings, including bridges/controllers hidden by default |
| `-Reset` | Remove the affinity override from the selected devices (restore the machine default) |
| `-Status` | Print every device with its current policy and cores. Changes nothing, needs no admin rights |

How to pass a switch depends on how you got the script:

| Installed via | Command |
|---------------|---------|
| PowerShell Gallery (PowerShell 7) | `interrupt-affinity-utility -ShowAll` |
| ZIP or clone | `.\Run.bat -ShowAll` from the script's folder |
| One-liner | `powershell -ExecutionPolicy Bypass -File "$env:USERPROFILE\interrupt-affinity-utility.ps1" -ShowAll` |

Calling `.\interrupt-affinity-utility.ps1` directly only works if your execution policy allows scripts — Windows blocks them by default, which is what `Run.bat` and `-ExecutionPolicy Bypass` get around.

## What It Does

1. **Scans** PCI devices and shows the graphics, network, USB and audio ones in a grid with their current affinity policy and assigned cores
2. **Lets you pick cores** in a second grid — on hybrid CPUs (Intel 12th gen+) every logical CPU is labeled **P-Core** or **E-Core**, and HT/SMT siblings are visible via the physical core column
3. **Backs up** the previous state of every selected device to a timestamped `affinity_undo_*.reg` file next to the script — **before** changing anything — and records each device's very first pre-tool state in a cumulative `affinity_undo_original.reg`
4. **Pins the interrupts** by writing the documented `DevicePolicy` / `AssignmentSetOverride` registry values

Rollback = double-click the undo file, then restart the device or reboot. No System Restore needed — works from Safe Mode too.

## Why Pin a Device's Interrupts?

When your GPU finishes a frame or your network card receives a packet, it raises an interrupt. A CPU core stops what it's doing and runs a short driver routine (the ISR), which queues the follow-up work (the DPC). Windows chooses that core. An **affinity policy** can limit the choice to the cores you name.

Guides recommend pinning a GPU, network card, USB controller or audio device to a P-core other than CPU 0 when you see:

- DPC latency spikes and frame-time stutters despite high FPS
- Audio popping / crackling under load
- Inconsistent input response in competitive games

We confirmed the pin holds (see [Verify](#verify-watch-the-interrupts-move)). Whether it fixes any of the above we have not measured yet, so measure your own system before and after. [Microsoft recommends using the default policy if applicable](https://learn.microsoft.com/windows-hardware/drivers/kernel/interrupt-affinity-and-priority).

## Requirements

| | |
|---|---|
| **Windows** | 10, 11 (64-bit, up to 64 logical processors) |
| **PowerShell** | Windows PowerShell 5.1 (ships with Windows 10/11); PowerShell 7 works too. Uses `Out-GridView`, which both have on Windows editions with a desktop. Windows Server Core is **not** supported: the script says so and stops before the scan, changing nothing; `-Status` works there too |
| **Rights** | Administrator (the script self-elevates via UAC); `-Status` needs none |

## How It Works

The affinity policy lives right next to the MSI settings, in the [documented](https://learn.microsoft.com/windows-hardware/drivers/kernel/interrupt-affinity-and-priority) registry key:

```
HKLM\SYSTEM\CurrentControlSet\Enum\PCI\<device>\<instance>\Device Parameters\Interrupt Management\Affinity Policy
    DevicePolicy           (DWORD)     which policy to use
    AssignmentSetOverride  (BINARY)    KAFFINITY bitmask: bit N = logical CPU N (little endian)
```

`DevicePolicy` values ([IRQ_DEVICE_POLICY](https://learn.microsoft.com/windows-hardware/drivers/ddi/wdm/ne-wdm-_irq_device_policy)):

| Value | Policy | Meaning |
| --- | --- | --- |
| absent / 0 | MachineDefault | Windows decides (the default) |
| 1 | AllCloseProcessors | Processors close to the device (NUMA) |
| 2 | OneCloseProcessor | One processor close to the device |
| 3 | AllProcessors | Any processor |
| 4 | **SpecifiedProcessors** | **Only the processors in `AssignmentSetOverride`** — what this script sets |
| 5 | SpreadMessages | Spread MSI-X messages across processors |
| 6 | Steered (system) | Windows interrupt steering manages the processors dynamically — set by the system, not by tools |

The script writes `DevicePolicy = 4` plus your core mask, and shows the current policy of every device in the grid — so a policy set earlier (by this script, GoInterruptPolicy, or a driver INF) is always visible before you change it.

P/E-core labels come from the `EfficiencyClass` field of the `GetSystemCpuSetInformation` Windows API, not from a clock-speed guess.

The new policy is read when the device's driver starts, so it takes effect after a device restart (disable/enable in Device Manager) or a reboot.

## Verify: Watch the Interrupts Move

After restarting the device, put it under load (for a NIC: download something; for a GPU: run a game) and watch where its interrupts are serviced:

- For NICs there is a per-device, per-CPU counter set — in PowerShell under load:

  ```powershell
  Get-CimInstance Win32_PerfFormattedData_Counters_PerProcessorNetworkInterfaceCardActivity |
      Where-Object { $_.InterruptsPersec -gt 0 } | Select-Object Name, InterruptsPersec
  ```

  The `Name` column is `<cpu>, <adapter>` — the CPU number switches to the core you pinned.
- **perfmon** → **Per Processor Network Interface Card Activity ▸ Interrupts/sec** shows the same thing graphically; for non-NIC devices use a trace (`xperf -a dpcisr`) or LatencyMon's per-CPU view.
- Or run the script with `-Status` (no admin rights needed) — it prints the current policy and core list of every device. That shows the setting is in place, not where the interrupts land; the checks above show that.

This exact check is how the utility was validated on a Realtek 2.5GbE NIC (i9-14900F): with the default policy its ISR ran on CPU 1; pinned to CPU 10 it moved to CPU 10 (~6600 interrupts/sec under a saturated download), pinned to CPU 20 it moved to CPU 20, and applying the undo files put it back on CPU 1. The receive DPCs kept landing on the RSS-owned CPUs throughout — see the [RSS FAQ](#why-dont-my-cores-change-anything-for-my-nic). We tested one core at a time, on this one device, and the raw logs are not published yet.

## Reverting

Three options:

1. Double-click the timestamped `affinity_undo_*.reg` file created before your change, then restart the device or reboot (restores the state before *that* run — including a policy written by another tool — and works from Safe Mode).
2. Double-click `affinity_undo_original.reg` — a cumulative snapshot of the state each device had before this script *first* touched it, no matter how many runs happened since.
3. Run the script again with `-Reset` (`.\Run.bat -Reset` from a ZIP or clone; [other install methods](#optional-switches) pass the switch differently) and select the same devices — this deletes `DevicePolicy` and `AssignmentSetOverride`, returning the device to the machine default. Note: if another tool had set a policy you want back, only the undo files restore it.

Prefer a System Restore point anyway? Create one yourself before running: `Checkpoint-Computer -Description "Before affinity"` (note: Windows silently skips it if a point was made within the last 24 hours).

## FAQ

### What is interrupt affinity (IRQ affinity)?

The set of CPU cores allowed to run a device's interrupt service routine (ISR). The deferred procedure call (DPC) that the ISR queues usually runs on the same core, but a network card with RSS (Receive Side Scaling) queues its receive DPCs on the cores RSS picks, so on such a card the policy moves only the ISR (see [Verify](#verify-watch-the-interrupts-move)). Windows computes the allowed cores from the device's *affinity policy*; this script sets that policy per device.

### Does pinning interrupts reduce input lag or increase FPS?

We have not measured either. What we checked is that the pin holds: a Realtek 2.5GbE card ran its interrupt routine on each of the two cores we chose (see [Verify](#verify-watch-the-interrupts-move)). The idea behind the tweak is that a device's ISR and DPCs wait less on a lightly loaded P-core than on a busy one. Whether that changes anything in your games, measure before and after (e.g. with LatencyMon or perfmon) instead of stacking tweaks blindly.

### Which cores should I pick on a hybrid CPU (P-cores vs E-cores)?

Start with one P-core that your game doesn't keep busy. The grid's **Type** column tells you which CPUs are P-cores, and on a CPU with Hyper-Threading or SMT, two CPUs with the same **PhysicalCore** number are two threads of one core.

- **One core or several?** The script accepts several, but we only tested one at a time. The author of GoInterruptPolicy [reports](https://github.com/spddl/GoInterruptPolicy#choosing-cpus) that on the systems tested so far Windows honored the policy only with exactly one CPU selected, and with several the interrupts fell back to CPU 0. If you pick more, [check where they land](#verify-watch-the-interrupts-move).
- **Two threads of one core?** Skip that. [Microsoft's Windows Server 2008 guidance for network adapters](https://learn.microsoft.com/biztalk/technical-guides/general-guidelines-for-improving-operating-system-performance) says it won't increase performance and could degrade it.
- **CPU 0?** Guides usually avoid it because they expect it to be busier. We have not measured that.

### Is it safe?

`DevicePolicy` and `AssignmentSetOverride` are documented, reversible registry values. Before every change the script saves a `.reg` undo file with the previous state of the values it changes. Worst case, a device that misbehaves with a restrictive mask reverts as soon as you apply the undo file and restart it (works from Safe Mode too). Don't pin *everything* to the same core: those devices would then compete for it.

### Is the Microsoft Interrupt-Affinity Policy Tool (IntPolicy) still available?

Not from Microsoft: [Bitsum reports](https://bitsum.com/irqcontrol/) that the download is gone from Microsoft's site. TechPowerUp still [hosts a copy](https://www.techpowerup.com/download/microsoft-interrupt-affinity-tool/). This script writes the same two registry values, so you don't need the old program to pin a device to chosen cores. It sets only the SpecifiedProcessors policy.

### How does it compare to GoInterruptPolicy and IRQControl?

All three set the same per-device policy and label P-cores and E-cores. The other two do more. Compared in December 2026:

| | This script | [GoInterruptPolicy](https://github.com/spddl/GoInterruptPolicy) | [IRQControl](https://bitsum.com/irqcontrol/) |
| --- | --- | --- | --- |
| What you run | A PowerShell script | An `.exe`, source on GitHub | An `.exe` from Bitsum, in beta |
| Undo | `.reg` file written before every change | `.reg` export you start yourself | Original settings saved before the first change |
| MSI mode and interrupt priority | No | Yes | Yes |
| Shows the CPUs Windows chose | No, only the setting | Yes, live | Yes |
| Restarts the device for you | No | On request | Yes, where it is safe |

Pick GoInterruptPolicy to watch interrupts live or to script changes from the command line. Pick IRQControl for a regular Windows app that also restarts devices. This script is for people who want to read the code before running it as administrator and get an undo file every time. MSI mode has its own script, [MSI Mode Utility](https://github.com/vadyaravadim/msi-mode-utility).

### What does "Registry value for affinity mask has unexpected type" mean?

It's an error about the affinity mask that people report from Microsoft's old IntPolicy tool ([example](https://forums.thefpsreview.com/threads/amd-radeon-rx-5700-series-overclocking.744/)). The mask is the `AssignmentSetOverride` value, and Microsoft allows three registry types for it: `REG_BINARY`, `REG_DWORD` and `REG_QWORD`. We have not reproduced the error. This script reads all three types, shows any other type as `Unreadable`, and writes `REG_BINARY`.

### Why don't my cores change anything for my NIC?

Three usual reasons: (1) the device wasn't restarted — the policy is read at driver start; (2) the policy shows `Default` again, for example after a driver update: check with `-Status`; (3) for NICs specifically, **RSS** (Receive Side Scaling) distributes receive processing across its own set of CPUs. Interrupt affinity and RSS interact: if you want to steer RSS itself, use `Set-NetAdapterRss -BaseProcessorNumber/-MaxProcessors` — the interrupt affinity policy is the right tool for pinning the interrupt itself, not for reshaping RSS spreading.

### Should I combine this with MSI mode?

They're complementary: [MSI Mode Utility](https://github.com/vadyaravadim/msi-mode-utility) switches *how* a device delivers interrupts (message-signaled instead of shared lines); this utility controls *where* they're serviced. The registry keys literally sit next to each other. Guides usually enable MSI first and pin affinity after it against DPC latency spikes that remain; we have not measured either against spikes.

### What about DevicePriority?

The same registry key also accepts a `DevicePriority` value (interrupt priority). This script doesn't touch it, and we have not measured what it does. Because the undo file is value-level, a `DevicePriority` set by another tool survives both this script's changes and its undo.

### Where are my NVMe drives?

Hidden on purpose: the default list holds only the devices that guides recommend pinning (graphics, network, USB and audio). Use `-ShowAll` to see storage controllers too. We have not measured what pinning an NVMe drive does.

### How do I remove the script itself?

Apply an undo file first if you want the old policies back (see [Reverting](#reverting)). Then delete what the script left: with the one-liner, `interrupt-affinity-utility.ps1`, an `interrupt-affinity-utility.ps1.bak` if there is one, and the `affinity_undo_*.reg` files and `affinity_undo_original.reg` in `%USERPROFILE%`; with the ZIP or a clone, the folder. From the PowerShell Gallery, the undo files sit in the folder `(Get-InstalledScript interrupt-affinity-utility).InstalledLocation` prints; delete them, then run `Uninstall-Script interrupt-affinity-utility`. The script installs nothing else.

## Related

- [MSI Mode Utility](https://github.com/vadyaravadim/msi-mode-utility) — enable MSI mode (Message Signaled Interrupts) for GPU, USB, network & audio devices
- [CPU Parking Disabler](https://github.com/vadyaravadim/cpu-parking-disabler) — disable CPU core parking on Windows 10/11, with the parked-core count shown before and after
- [Timer Resolution Utility](https://github.com/vadyaravadim/timer-resolution-utility) — set 0.5 ms timer resolution, disable dynamic tick, un-force HPET — with a built-in Sleep(1) benchmark
- [GameDVR & FSO Disabler](https://github.com/vadyaravadim/gamedvr-fso-disabler) — disable Game DVR / Xbox Game Bar capture and Fullscreen Optimizations on Windows 10/11
- [Remove Hidden Devices](https://github.com/vadyaravadim/remove-hidden-devices) — remove ghost / hidden devices left behind by unplugged USB sticks, headsets & dongles cluttering Device Manager

Also from the author: [RigPolice Probe](https://github.com/vadyaravadim/rigpolice-probe) (beta) reads your BIOS settings and sensors from Windows and compares two snapshots. It is checked on one MSI board so far, so reports from other boards help.

Same idea across the series: one transparent PowerShell script, no binaries, you see exactly what changes.

## Disclaimer

Editing interrupt settings can, in rare cases, cause a device to fail to start. A reboot and reverting the value fixes it. Use at your own risk.

## License

[MIT](LICENSE) — use at your own risk.

---

<div align="center">

If this helped, consider giving it a ⭐

[Report Issues](https://github.com/vadyaravadim/interrupt-affinity-utility/issues)

</div>
