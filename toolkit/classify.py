#!/usr/bin/env python3
"""Classify krash2 manifest into buckets; write report md + summary json."""
import csv, json, os, re, sys

R = "/data/agents/krash-import"
MANIFEST = os.path.join(R, "krash2-manifest.csv")
REPORT = os.path.join(R, "reports", "krash2-classification.md")
SUMMARY = os.path.join(R, "reports", "krash2-summary.json")

VIDEO = {".mkv", ".mp4", ".avi", ".m4v", ".mov", ".wmv", ".flv", ".webm", ".ts", ".mpg", ".mpeg", ".vob"}
SUBS = {".srt", ".sub", ".ass", ".ssa", ".vtt", ".idx"}
META = {".nfo"}
ART = {".jpg", ".jpeg", ".png"}
BOOKS = {".pdf", ".epub", ".mobi", ".azw3", ".cbz", ".cbr"}
MUSIC = {".mp3", ".flac", ".wav", ".m4a", ".aac", ".ogg", ".opus"}
JUNK = {".exe", ".msi", ".zip", ".rar", ".7z", ".iso", ".img", ".bat", ".cmd", ".dll", ".lnk", ".url", ".torrent", ".part", ".tmp", ".log", ".db", ".ini", ".dat", ".sys", ".bin", ".apk", ".crx"}
TV_RE = re.compile(r"[sS]\d{1,2}[eE]\d{1,2}")
SEASON_RE = re.compile(r"season\s*\d+", re.I)
YEAR_RE = re.compile(r"\((19|20)\d{2}\)")

def bucket_for(path: str, ext: str) -> str:
    if ext in JUNK:
        return "junk"
    if TV_RE.search(path) or SEASON_RE.search(path):
        return "tv_episode"
    if ext in VIDEO:
        return "movie" if YEAR_RE.search(path) else "video_other"
    if ext in BOOKS:
        return "books"
    if ext in MUSIC:
        return "music"
    if ext in SUBS:
        return "subs"
    if ext in META:
        return "meta"
    if ext in ART:
        return "art"
    return "other"

def main():
    if not os.path.exists(MANIFEST):
        sys.exit("no manifest at " + MANIFEST)
    files = 0
    bytes_total = 0
    buckets = {}
    tops = {}
    with open(MANIFEST, newline="", encoding="utf-8-sig", errors="replace") as fh:
        rd = csv.reader(fh)
        for row in rd:
            if len(row) < 2:
                continue
            p, ln = row[0], row[1]
            if p == "FullName":
                continue
            p = p.replace("\\", "/")
            try:
                size = int(ln)
            except ValueError:
                size = 0
            ext = os.path.splitext(p)[1].lower()
            b = bucket_for(p, ext)
            files += 1
            bytes_total += size
            buckets.setdefault(b, {"files": 0, "bytes": 0})
            buckets[b]["files"] += 1
            buckets[b]["bytes"] += size
            parts = p.split("/")
            top = parts[1] if len(parts) > 1 else "(root)"
            t = tops.setdefault(top, {"files": 0, "bytes": 0, "tv": 0, "movie": 0})
            t["files"] += 1
            t["bytes"] += size
            if b == "tv_episode":
                t["tv"] += 1
            if b == "movie":
                t["movie"] += 1
    top_list = []
    for name, t in tops.items():
        kind = "tv" if t["tv"] > t["movie"] else ("movie" if t["movie"] > 0 else "other")
        top_list.append({"name": name, "files": t["files"], "bytes": t["bytes"], "kind": kind})
    top_list.sort(key=lambda x: -x["bytes"])
    summary = {"files": files, "bytes_total": bytes_total, "buckets": buckets, "top_folders": top_list[:40]}
    os.makedirs(os.path.dirname(SUMMARY), exist_ok=True)
    with open(SUMMARY, "w") as fh:
        json.dump(summary, fh, indent=1)

    def gb(x):
        return round(x / 2**30, 2)

    lines = ["# krash2 share classification", ""]
    lines.append(f"Files: **{files}**, total: **{gb(bytes_total)} GB**")
    lines.append("")
    lines.append("## Buckets")
    for b in sorted(buckets, key=lambda k: -buckets[k]["bytes"]):
        v = buckets[b]
        lines.append(f"- {b}: {v['files']} files, {gb(v['bytes'])} GB")
    lines.append("")
    lines.append("## Top folders by size")
    for t in top_list[:40]:
        lines.append(f"- [{t['kind']}] {t['name']}: {t['files']} files, {gb(t['bytes'])} GB")
    with open(REPORT, "w") as fh:
        fh.write("\n".join(lines) + "\n")
    print(f"classify done: {files} files, {gb(bytes_total)} GB")
    print("CLASSIFY_OK")

if __name__ == "__main__":
    main()
