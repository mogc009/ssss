"""Add measured Android fixture timings and APK size to the release notes."""

import argparse
import json
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("current", type=Path)
parser.add_argument("previous", type=Path)
parser.add_argument("previous_size", type=int)
args = parser.parse_args()

current = json.loads(args.current.read_text())
current["apk_bytes"] = Path("ibetoo.apk").stat().st_size
previous = json.loads(args.previous.read_text()) if args.previous.is_file() else {}
previous["apk_bytes"] = args.previous_size
current["timing_fixture_version"] = 1
Path("performance.json").write_text(json.dumps(current, indent=2) + "\n")

measurements = {
    "remote_fixture_first_frame_ms": ("أول صورة من فيديو HTTP تجريبي", "ms"),
    "first_frame_ms": ("أول صورة من ملف محلي", "ms"),
    "cached_search_result_ms": ("أول نتيجة بحث محفوظة", "ms"),
    "library_first_item_ms": ("أول عنصر ظاهر في مكتبة الاختبار", "ms"),
    "apk_bytes": ("حجم APK الموقّع", "bytes"),
}
print("\n### قياسات البناء\n")
print("| القياس | الحالي | الإصدار السابق | الفرق |")
print("|---|---:|---:|---:|")
for key, (name, unit) in measurements.items():
    now = current[key]
    before = previous.get(key)
    comparable = key == "apk_bytes" or previous.get("timing_fixture_version") == current["timing_fixture_version"]
    if key == "library_first_item_ms":
        comparable = comparable and previous.get("library_test_items") == current.get("library_test_items")
    if comparable and type(before) is int and before > 0:
        print(f"| {name} | {now:,} {unit} | {before:,} {unit} | {now - before:+,} {unit} |")
    else:
        print(f"| {name} | {now:,} {unit} | — | — |")
print("\nتوقيت التشغيل والبحث والمكتبة مقاس ببيانات اختبار على محاكي أندرويد.")
if "debug_fixture_engine_after_bytes" in current:
    before_engine = current["debug_fixture_engine_before_bytes"]
    after_engine = current["debug_fixture_engine_after_bytes"]
    print(f"\nملفات المحرك في نسخة المحاكي قبل التجهيز وبعده: {before_engine:,} ← {after_engine:,} بايت.")
    installed = current.get("debug_fixture_installed_app_bytes")
    if installed is not None:
        print(f"حجم تثبيت نسخة المحاكي التجريبية حسب أندرويد: {installed:,} بايت (مش حجم تثبيت نسخة الموبايل).")
