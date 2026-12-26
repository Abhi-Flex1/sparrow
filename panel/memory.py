"""macOS host memory estimator and automatic --max-memory budgeter for Sparrow.

Mirrors runtime/engine/MemoryGovernor.cpp (estimateHostMemory, compressionSavings) and
RuntimeResources.mm (requireStartupHeadroom): during load and warmup the engine refuses to
start while reclaimable memory drops below macOS reserve (~10% of RAM) or pressure is critical.

usage: python3 -I panel/memory.py            print reclaimable memory and automatic budget
       python3 -I panel/memory.py --mib      print only the automatic budget in MiB
"""
import re
import subprocess
import sys

MiB = 1024 * 1024
MIN_BUDGET_MIB = 7424       # Minimum recommended budget for Qwen4-35B-A3B IQ2_XS at 96K context
DEFAULT_16G_MAX_MIB = 9216  # Calibrated safe ceiling on 16GB Macs alongside everyday desktop apps
STEP_MIB = 256              # Step-down increment if macOS refuses startup headroom

# Calibrated on a 16GB Apple Silicon M3 MacBook Air: observed drop in macOS reclaimable
# memory from pre-launch to the lowest point during load + warmup, per --max-memory budget.
# macOS swaps background apps out as the engine grows, so the drop is smaller than the budget.
TAKE_TABLE = [(7424, 4160), (8192, 4591), (8704, 5703), (9216, 6037)]
MARGIN_MIB = 0

_PRESSURE = {1: "normal", 2: "warning", 4: "critical"}


def _vm_pages():
    out = subprocess.run(["vm_stat"], capture_output=True, text=True, check=True).stdout
    page = int(re.search(r"page size of (\d+) bytes", out).group(1))
    v = {k.strip().strip('"'): int(n) for k, n in re.findall(r"^([^:\n]+):\s+(\d+)\.", out, re.M)}
    return page, v


def pressure():
    out = subprocess.run(
        ["sysctl", "-n", "kern.memorystatus_vm_pressure_level"],
        capture_output=True, text=True,
    ).stdout
    try:
        return _PRESSURE.get(int(out.strip()), "unknown")
    except ValueError:
        return "unknown"


def _compression_savings(anonymous, compressor, compressed):
    if not compressor or compressed // 2 >= compressor:
        return anonymous // 2
    if compressed <= compressor:
        return 0
    return anonymous - anonymous * compressor // compressed


def max_budget_for_host(total_mib):
    """Upper automatic budget bound: 9216 MiB on 16GB Macs, scaled gently on larger Macs."""
    if total_mib <= 18432:
        return DEFAULT_16G_MAX_MIB
    return max(DEFAULT_16G_MAX_MIB, ((int(total_mib * 0.65) // STEP_MIB) * STEP_MIB))


def host_memory():
    """Return macOS memory stats in MiB, computing 'reclaimable' the same way Splash/Sparrow does."""
    page, v = _vm_pages()
    press = pressure()
    pages = (
        v.get("Pages free", 0)
        - v.get("Pages speculative", 0)
        + v.get("File-backed pages", 0)
        + v.get("Pages purgeable", 0)
    )
    credit = 0 if press == "critical" else _compression_savings(
        v.get("Anonymous pages", 0),
        v.get("Pages occupied by compressor", 0),
        v.get("Pages stored in compressor", 0),
    )
    swap = subprocess.run(["sysctl", "-n", "vm.swapusage"], capture_output=True, text=True).stdout
    m = re.search(r"total = ([\d.]+)M\s+used = ([\d.]+)M", swap)
    total = int(subprocess.run(["sysctl", "-n", "hw.memsize"], capture_output=True, text=True).stdout) // MiB
    reserve_mib = max(1024, int(total * 0.10))
    return {
        "reclaimable_mib": (pages + credit) * page // MiB,
        "free_mib": v.get("Pages free", 0) * page // MiB,
        "wired_mib": v.get("Pages wired down", 0) * page // MiB,
        "compressed_mib": v.get("Pages occupied by compressor", 0) * page // MiB,
        "swap_used_mib": float(m.group(2)) if m else 0.0,
        "swap_total_mib": float(m.group(1)) if m else 0.0,
        "total_mib": total,
        "pressure": press,
        "reserve_mib": reserve_mib,
    }


def _take(budget_mib):
    """Interpolated drop in reclaimable memory for a given budget."""
    t = TAKE_TABLE
    for (b0, y0), (b1, y1) in zip(t, t[1:]):
        if budget_mib <= b1 or (b1, y1) == t[-1]:
            return y0 + (y1 - y0) * (budget_mib - b0) / (b1 - b0)
    return budget_mib * 0.65


def auto_budget(reclaimable_mib=None, host=None):
    """Largest --max-memory (MiB, multiple of STEP_MIB) expected to stay above macOS reserve
    through warmup. Returns (budget_mib, fits)."""
    if host is None:
        host = host_memory()
    if reclaimable_mib is None:
        reclaimable_mib = host["reclaimable_mib"]
    reserve_mib = host["reserve_mib"]
    max_mib = max_budget_for_host(host["total_mib"])
    room = reclaimable_mib - reserve_mib - MARGIN_MIB
    fit = None
    for b in range(MIN_BUDGET_MIB, max_mib + 1, STEP_MIB):
        if _take(b) <= room:
            fit = b
    return (fit, True) if fit else (MIN_BUDGET_MIB, False)


def fmt(mib):
    return f"{mib}M"


if __name__ == "__main__":
    h = host_memory()
    b, fits = auto_budget(h["reclaimable_mib"], host=h)
    if "--mib" in sys.argv:
        print(b)
    else:
        print(
            f"reclaimable {h['reclaimable_mib']} MiB (macOS reserve > {h['reserve_mib']} MiB), "
            f"pressure {h['pressure']}, swap {h['swap_used_mib']:.0f}/{h['swap_total_mib']:.0f} MiB"
        )
        print(
            f"automatic budget --max-memory {fmt(b)}"
            + ("" if fits else "  (tight headroom: consider closing heavy apps first)")
        )
