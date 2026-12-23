#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把合成好的 WAV 与封面打包为试听 MP3（ID3 元数据 + 内嵌封面），
写出 tracks.json，并校验解码、路径、封面尺寸与歌词时轴。

用法: python3 pack_demo.py [--verify-only]
"""
import json
import os
import re
import subprocess
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(os.path.dirname(HERE)), "Demo")
BUILD = "/tmp/nami-build"

TRACKS = [
    {
        "id": "demo-coast-sunset",
        "title": "海岸日落",
        "artist": "Nami Studio",
        "album": "三幕风景",
        "wav": "track1.wav",
        "audio": "coast-sunset.mp3",
        "cover": "coast-sunset.jpg",
        "track_no": 1,
        "lyrics": [
            "[00:01.50]潮声把黄昏推近",
            "[00:12.00]金色的风，落在肩头",
            "[00:24.00]远处的浪，一遍遍写着归途",
            "[00:36.00]我们沿着光的边缘慢慢走",
            "[00:48.00]把没说完的话交给海",
            "[01:00.00]落日沉下去的时候",
            "[01:12.00]整片海都在发亮",
            "[01:20.00]（器乐渐远）",
        ],
    },
    {
        "id": "demo-night-tram",
        "title": "雨夜电车",
        "artist": "Nami Studio",
        "album": "三幕风景",
        "wav": "track2.wav",
        "audio": "night-tram.mp3",
        "cover": "night-tram.jpg",
        "track_no": 2,
        "lyrics": [
            "[00:01.50]雨落在车窗上，把霓虹揉成河",
            "[00:10.00]末班电车穿过湿漉漉的城",
            "[00:20.00]每一站，都亮着一盏等谁回家的灯",
            "[00:30.00]铁轨哼着旧调子",
            "[00:40.00]我把今天折好，放进口袋",
            "[00:50.00]雨声渐大，像谁在耳边低语",
            "[01:05.00]下一站，天就快亮了",
            "[01:15.00]（器乐渐远）",
        ],
    },
    {
        "id": "demo-valley-morning",
        "title": "雾谷晨光",
        "artist": "Nami Studio",
        "album": "三幕风景",
        "wav": "track3.wav",
        "audio": "valley-morning.mp3",
        "cover": "valley-morning.jpg",
        "track_no": 3,
        "lyrics": [
            "[00:01.50]雾从山谷里醒来",
            "[00:13.33]第一缕光，落在松针上",
            "[00:26.67]溪水把天空轻轻带走",
            "[00:40.00]风穿过林梢，像一句早安",
            "[00:53.33]远山一层一层，褪去青色",
            "[01:06.67]所有的安静，都有了回声",
            "[01:20.00]（器乐渐远）",
        ],
    },
]


def run(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def encode(t):
    wav = os.path.join(BUILD, t["wav"])
    if not os.path.exists(wav):
        raise SystemExit(f"missing wav: {wav} (run build_audio.py first)")
    cover = os.path.join(OUT, t["cover"])
    dst = os.path.join(OUT, t["audio"])
    cmd = [
        "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
        "-i", wav, "-i", cover,
        "-map", "0:a:0", "-map", "1:v:0",
        "-c:a", "libmp3lame", "-q:a", "0", "-ar", "44100", "-ac", "2",
        "-c:v", "copy", "-id3v2_version", "3",
        "-metadata", f"title={t['title']}",
        "-metadata", f"artist={t['artist']}",
        "-metadata", f"album={t['album']}",
        "-metadata", f"track={t['track_no']}/3",
        "-metadata", "date=2026",
        "-metadata:s:v", "title=Album cover",
        "-metadata:s:v", "comment=Cover (front)",
        "-disposition:v:0", "attached_pic",
        dst,
    ]
    p = run(cmd)
    if p.returncode != 0:
        raise SystemExit(f"ffmpeg failed for {t['audio']}: {p.stderr[:400]}")
    print("encoded", dst, os.path.getsize(dst), "bytes")


def probe(path):
    p = run(["ffprobe", "-v", "error", "-show_entries",
             "format=duration,format_name:stream=codec_name,codec_type,width,height,sample_rate,channels",
             "-of", "json", path])
    if p.returncode != 0:
        raise SystemExit(f"ffprobe failed: {p.stderr[:300]}")
    return json.loads(p.stdout)


def loudness(path):
    p = run(["ffmpeg", "-hide_banner", "-nostats", "-i", path,
             "-af", "loudnorm=I=-16:TP=-1.5:LRA=11:print_format=json", "-f", "null", "-"])
    txt = p.stderr
    i, j = txt.rfind("{"), txt.rfind("}")
    try:
        d = json.loads(txt[i:j + 1])
        return float(d["input_i"]), float(d["input_tp"])
    except Exception:
        return float("nan"), float("nan")


LRC_RE = re.compile(r"^\[(\d{2}):(\d{2})\.(\d{2})\](.+)$")


def verify():
    ok = True
    tracks_json = os.path.join(OUT, "tracks.json")
    data = json.load(open(tracks_json, encoding="utf-8"))
    if not isinstance(data, list) or len(data) != 3:
        raise SystemExit("tracks.json must be an array of 3 tracks")
    need = {"id", "title", "artist", "album", "audio", "cover", "lyrics"}
    seen_ids = set()
    for i, t in enumerate(data):
        print(f"\n== [{i + 1}] {t.get('title')} ({t.get('id')})")
        if set(t.keys()) != need:
            ok = False
            print("  KEYS MISMATCH:", sorted(t.keys()))
        if t["id"] in seen_ids:
            ok = False
            print("  duplicate id")
        seen_ids.add(t["id"])
        audio = os.path.join(OUT, t["audio"])
        cover = os.path.join(OUT, t["cover"])
        for label, path in (("audio", audio), ("cover", cover)):
            if not os.path.exists(path):
                ok = False
                print(f"  MISSING {label}: {path}")
        if not os.path.exists(audio):
            continue
        info = probe(audio)
        streams = info.get("streams", [])
        a = [s for s in streams if s.get("codec_type") == "audio"]
        v = [s for s in streams if s.get("codec_type") == "video"]
        dur = float(info["format"]["duration"])
        dec = run(["ffmpeg", "-v", "error", "-i", audio, "-f", "null", "-"])
        decode_ok = dec.returncode == 0 and not dec.stderr.strip()
        lufs, tp = loudness(audio)
        print(f"  audio: {t['audio']}  dur={dur:.2f}s  codec={a[0]['codec_name'] if a else '?'} "
              f"{a[0]['sample_rate'] if a else '?'}Hz {a[0]['channels'] if a else '?'}ch  "
              f"cover_stream={'yes' if v else 'no'}({v[0].get('width')}x{v[0].get('height')})")
        print(f"  decode_ok={decode_ok}  LUFS={lufs:.1f}  TP={tp:.1f} dBTP  size={os.path.getsize(audio) / 1024:.0f} KB")
        if not decode_ok:
            ok = False
        if not a or a[0].get("codec_name") != "mp3" or a[0].get("sample_rate") != "44100":
            ok = False
            print("  BAD AUDIO STREAM")
        if not (40.0 <= dur <= 120.0):
            ok = False
            print("  DURATION OUT OF RANGE")
        if not v:
            ok = False
            print("  NO EMBEDDED COVER STREAM")
        if os.path.exists(cover):
            im = Image.open(cover)
            print(f"  cover: {t['cover']}  {im.size[0]}x{im.size[1]}  {im.format}  mode={im.mode}")
            if im.size != (900, 900) or im.format != "JPEG":
                ok = False
                print("  BAD COVER DIMENSIONS/FORMAT")
        # lyrics
        times = []
        for line in t["lyrics"].split("\n"):
            m = LRC_RE.match(line.strip())
            if not m:
                ok = False
                print("  BAD LRC LINE:", line)
                continue
            sec = int(m.group(1)) * 60 + int(m.group(2)) + int(m.group(3)) / 100.0
            times.append(sec)
        if times != sorted(times):
            ok = False
            print("  LRC NOT SORTED")
        if times and (times[-1] > dur - 1.0 or times[0] < 0):
            ok = False
            print(f"  LRC TIME OUT OF RANGE (last {times[-1]:.2f} vs dur {dur:.2f})")
        print(f"  lyrics: {len(times)} lines, {times[0]:.2f}s .. {times[-1]:.2f}s")
    print("\nVERIFY:", "OK" if ok else "FAILED")
    return ok


def main():
    if "--verify-only" not in sys.argv:
        for t in TRACKS:
            encode(t)
        arr = []
        for t in TRACKS:
            arr.append({
                "id": t["id"], "title": t["title"], "artist": t["artist"], "album": t["album"],
                "audio": t["audio"], "cover": t["cover"], "lyrics": "\n".join(t["lyrics"]),
            })
        with open(os.path.join(OUT, "tracks.json"), "w", encoding="utf-8") as f:
            json.dump(arr, f, ensure_ascii=False, indent=2)
            f.write("\n")
        print("wrote tracks.json")
    ok = verify()
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
