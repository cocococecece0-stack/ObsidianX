# SPDX-License-Identifier: GPL-3.0-only
"""Compare local ObsidianX CSV sessions without reading or uploading game logs."""
import argparse
import csv
import math
from pathlib import Path


def samples(path):
    with path.open(encoding="utf-8-sig", newline="") as handle:
        reader = csv.DictReader(handle)
        required = {"seconds", "fps", "cpu_percent", "thermal", "memory_warning"}
        if not required.issubset(reader.fieldnames or []):
            raise ValueError("Нужен CSV из меню «Отчёт»")
        keys = required.union({"slow_33ms", "stalls_100ms", "longest_ms"} & set(reader.fieldnames))
        rows = []
        for record in reader:
            row = {k: float(record[k] or "nan") for k in keys}
            if not all(math.isfinite(x) and x >= 0 for x in row.values()):
                raise ValueError("Повреждена строка %d" % reader.line_num)
            if rows and row["seconds"] <= rows[-1]["seconds"]:
                raise ValueError("Время не возрастает")
            rows.append(row)
    if not rows:
        raise ValueError("Нет замеров")
    return rows


def metrics(rows, start, end):
    window = [r for r in rows if start <= r["seconds"] <= end]
    if not window:
        raise ValueError("Нет данных в этом интервале")
    fps = sorted(r["fps"] for r in window)
    hot = next((r["seconds"] for r in window if r["thermal"] >= 2), None)
    total = lambda key: sum(r[key] for r in window)
    values = {
        "Замеров": len(window),
        "FPS, среднее": round(sum(fps) / len(window), 1),
        "FPS, нижний 5-й процентиль замеров": fps[math.ceil(.05 * len(window))-1],
        "CPU процесса, %": round(total("cpu_percent") / len(window), 1),
        "Первый сильный нагрев в интервале, секунда с запуска": hot if hot is not None else "нет",
        "Предупреждений памяти": int(total("memory_warning")),
    }
    for key, label in [("slow_33ms", "Кадров >33 мс"), ("stalls_100ms", "Из них ≥100 мс")]:
        values[label] = int(total(key)) if key in window[0] else "—"
    values["Макс. интервал, мс"] = int(max(r["longest_ms"] for r in window)) if "longest_ms" in window[0] else "—"
    return values


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", type=Path, nargs="+")
    parser.add_argument("--start", type=float, default=0)
    parser.add_argument("--end", type=float, default=math.inf)
    args = parser.parse_args()
    try:
        runs = [samples(f) for f in args.files]
        start = max(args.start, *(r[0]["seconds"] for r in runs))
        end = min(args.end, *(r[-1]["seconds"] for r in runs))
        reports = [metrics(r, start, end) for r in runs]
    except (ValueError, OSError, csv.Error) as exc:
        parser.error(str(exc))
    print(f"{start:g}–{end:g} с", *(f.name for f in args.files), sep="  |  ")
    for name in reports[0]:
        print(name, *(report[name] for report in reports), sep="  |  ")
