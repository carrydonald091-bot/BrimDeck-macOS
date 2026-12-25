#!/usr/bin/env python3
"""Antigravity-first local collector & USD pricing engine for BrimDeck macOS (Python 3.9 stdlib)."""

import datetime
import glob
import gzip
import json
import os
import plistlib
import re
import sqlite3
import ssl
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

HOME = os.path.expanduser("~")
SUPPORT_DIR = os.path.join(HOME, "Library", "Application Support", "BrimDeck")
WEATHER_CACHE = os.path.join(SUPPORT_DIR, "weather-cache.json")
PRICE_CACHE = os.path.join(SUPPORT_DIR, "model-prices.json")
STEPS_CACHE = os.path.join(SUPPORT_DIR, "ag-steps-cache.json")

PRICE_REFRESH_INTERVAL = 86400  # 24h

# Verified USD per-token list prices (fallback + immediate offline accuracy, sourced from OpenRouter 2026-12-25)
BUILTIN_PRICES = {
    "google/gemini-4-neon": {"id": "google/gemini-4-neon", "in": 3.0e-6, "out": 15.0e-6, "cr": 0.15e-6, "cw": None},
    "google/gemini-helium": {"id": "google/gemini-helium", "in": 1.5e-6, "out": 7.5e-6, "cr": 0.075e-6, "cw": None},
    "google/gemini-4-hydrogen": {"id": "google/gemini-4-hydrogen", "in": 1.5e-6, "out": 7.5e-6, "cr": 0.075e-6, "cw": None},
    "google/gemini-4-carbon": {"id": "google/gemini-4-carbon", "in": 4.0e-6, "out": 20.0e-6, "cr": 0.2e-6, "cw": None},
    "google/gemini-3.8-flash": {"id": "google/gemini-3.8-flash", "in": 0.825e-6, "out": 4.125e-6, "cr": 0.0825e-6, "cw": 0.0416667e-6},
    "google/gemini-3.5-flash": {"id": "google/gemini-3.5-flash", "in": 0.5e-6, "out": 3.0e-6, "cr": 0.05e-6, "cw": None},
    "google/gemini-3.5-flash-lite": {"id": "google/gemini-3.5-flash-lite", "in": 0.25e-6, "out": 1.5e-6, "cr": 0.025e-6, "cw": None},
    "google/gemini-3.1-pro-preview": {"id": "google/gemini-3.1-pro-preview", "in": 2.0e-6, "out": 12.0e-6, "cr": 0.2e-6, "cw": None},
    "google/gemini-2.5-pro": {"id": "google/gemini-2.5-pro", "in": 1.25e-6, "out": 10.0e-6, "cr": 0.125e-6, "cw": None},
    "google/gemini-2.5-flash": {"id": "google/gemini-2.5-flash", "in": 0.3e-6, "out": 2.5e-6, "cr": 0.03e-6, "cw": None},
    "anthropic/claude-opus-5-6": {"id": "anthropic/claude-opus-5.6", "in": 4.0e-6, "out": 20.0e-6, "cr": 0.2e-6, "cw": 5.0e-6},
    "anthropic/claude-sonnet-5-6": {"id": "anthropic/claude-sonnet-5.6", "in": 2.0e-6, "out": 10.0e-6, "cr": 0.1e-6, "cw": 2.5e-6},
    "anthropic/claude-opus-5-5": {"id": "anthropic/claude-opus-5.5", "in": 4.0e-6, "out": 20.0e-6, "cr": 0.2e-6, "cw": 5.0e-6},
    "anthropic/claude-sonnet-5-5": {"id": "anthropic/claude-sonnet-5.5", "in": 2.0e-6, "out": 10.0e-6, "cr": 0.1e-6, "cw": 2.5e-6},
    "anthropic/claude-opus-5": {"id": "anthropic/claude-opus-5", "in": 5.0e-6, "out": 25.0e-6, "cr": 0.5e-6, "cw": 6.25e-6},
    "anthropic/claude-sonnet-5": {"id": "anthropic/claude-sonnet-5", "in": 2.0e-6, "out": 10.0e-6, "cr": 0.2e-6, "cw": 2.5e-6},
    "anthropic/claude-opus-4-6": {"id": "anthropic/claude-opus-4.6", "in": 5.0e-6, "out": 25.0e-6, "cr": 0.5e-6, "cw": 6.25e-6},
    "anthropic/claude-sonnet-4-6": {"id": "anthropic/claude-sonnet-4.6", "in": 3.0e-6, "out": 15.0e-6, "cr": 0.3e-6, "cw": 3.75e-6},
    "anthropic/claude-sonnet-4-5": {"id": "anthropic/claude-sonnet-4.5", "in": 3.0e-6, "out": 15.0e-6, "cr": 0.3e-6, "cw": 3.75e-6},
}


def is_pid_alive(pid):
    try:
        pid = int(pid)
        if pid <= 0:
            return False
        os.kill(pid, 0)
        return True
    except Exception:
        return False


def pgrep_alive(pattern):
    try:
        res = subprocess.run(
            ["pgrep", "-fi", pattern],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=2,
            text=True,
        )
        return res.returncode == 0 and bool(res.stdout.strip())
    except Exception:
        return False


# MARK: - Time & Label Formatting (BrimDeck UI.cs parity)

def display_plan(plan):
    raw = (plan or "").strip()
    low = raw.lower()
    mapping = {
        "prolite": "Pro Lite",
        "pro": "Pro",
        "google ai pro": "Pro",
        "google ai ultra": "Ultra",
        "ultra": "Ultra",
        "plus": "Plus",
        "free": "Free",
        "max": "Max",
        "team": "Team",
        "business": "Business",
        "ent26": "Enterprise",
        "enterprise": "Enterprise",
    }
    return mapping.get(low, raw)


def parse_iso_epoch(val):
    if not val or not isinstance(val, str):
        return None
    s = val.strip()
    try:
        if s.endswith("Z"):
            s = s[:-1] + "+00:00"
        # Trim sub-microsecond precision if present (Python 3.9 fromisoformat expects 0/3/6 fractional digits)
        m = re.match(r"^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(\.(\d+))?([+-]\d{2}:\d{2})$", s)
        if m:
            base, _, frac, tz = m.groups()
            if frac:
                frac = (frac + "000000")[:6]
                s = f"{base}.{frac}{tz}"
            else:
                s = f"{base}{tz}"
        dt = datetime.datetime.fromisoformat(s)
        return dt.timestamp()
    except Exception:
        return None


def short_reset_zh(reset_epoch, now_ts):
    if reset_epoch is None:
        return ""
    rem = reset_epoch - now_ts
    if rem <= 0:
        return "待重置"
    days = int(rem // 86400)
    hours = int((rem % 86400) // 3600)
    mins = int((rem % 3600) // 60)
    if days >= 1:
        return f"{days} 天 {hours} 时后"
    if hours >= 1:
        return f"{hours} 时 {mins} 分后"
    m = max(1, int((rem + 59) // 60))
    return f"{m} 分后"


def reset_clock_str(reset_epoch):
    if reset_epoch is None:
        return ""
    dt = datetime.datetime.fromtimestamp(reset_epoch)
    today = datetime.date.today()
    if dt.date() == today:
        return dt.strftime("%H:%M")
    return dt.strftime("%m-%d %H:%M")


def compute_pace(reset_epoch, window_minutes, now_ts):
    if reset_epoch is None or not window_minutes or window_minutes <= 0:
        return None
    length = float(window_minutes) * 60.0
    remaining = reset_epoch - now_ts
    if remaining <= 0 or remaining > length:
        return None
    return round(max(0.0, min(1.0, (length - remaining) / length)), 4)


# MARK: - Antigravity Live Quota RPC (UsageService.cs + LogReader.cs parity)

def antigravity_bucket_meta(bucket, group_name):
    bid = str(bucket.get("bucketId") or "")
    window = str(bucket.get("window") or "").lower()
    if not window:
        low_id = bid.lower()
        if low_id.endswith("-5h"):
            window = "5h"
        elif low_id.endswith("-weekly"):
            window = "weekly"
    if window == "5h":
        period, minutes = "5 小时", 300
    elif window in ("daily", "1d"):
        period, minutes = "每日", 1440
    elif window in ("weekly", "7d"):
        period, minutes = "每周", 10080
    else:
        period = str(bucket.get("displayName") or bid).strip()
        minutes = None

    low_id = bid.lower()
    if "argon" in low_id:
        group_id, group_label = "argon", "Argon"
    elif low_id.startswith("gemini-") or "gemini" in str(group_name).lower():
        group_id, group_label = "gemini", "Gemini"
    elif low_id.startswith("3p-") or "claude" in str(group_name).lower():
        group_id, group_label = "claude", "Claude"
    else:
        clean_g = str(group_name or "Other").replace("·", " ").strip()
        group_id, group_label = clean_g.lower(), clean_g

    clean_p = period.replace("·", " ").strip()
    label = f"{group_label} {clean_p}" if group_label else clean_p
    short_label = clean_p
    return group_id, group_label, label, short_label, minutes


def parse_quota_groups(root_json, now_ts):
    raw_groups = ((root_json.get("response") or {}).get("groups")) or root_json.get("groups") or []
    grouped = {}
    for g in raw_groups:
        gname = str(g.get("displayName") or "")
        for b in (g.get("buckets") or []):
            if b.get("disabled") is True:
                continue
            frac = b.get("remainingFraction")
            if not isinstance(frac, (int, float)):
                continue
            clamped = max(0.0, min(1.0, float(frac)))
            used = (1.0 - clamped) * 100.0
            rem = 100.0 - used
            gid, glabel, label, short_label, minutes = antigravity_bucket_meta(b, gname)
            reset_iso = b.get("resetTime")
            reset_ep = parse_iso_epoch(reset_iso) if isinstance(reset_iso, str) else None
            entry = {
                "id": str(b.get("bucketId") or label),
                "label": label,
                "shortLabel": short_label,
                "windowMinutes": minutes if minutes is not None else 999999,
                "usedPercent": round(used, 2),
                "remainingPercent": round(rem, 2),
                "resetIso": reset_iso if isinstance(reset_iso, str) else None,
                "resetEpoch": reset_ep,
                "shortReset": short_reset_zh(reset_ep, now_ts),
                "resetClock": reset_clock_str(reset_ep),
                "pace": compute_pace(reset_ep, minutes, now_ts),
            }
            grouped.setdefault(gid, {"id": gid, "name": glabel, "quotas": []})["quotas"].append(entry)

    # Order groups: Gemini first, then Argon, then Claude, then others
    order_rank = {"gemini": 0, "argon": 1, "claude": 2}
    groups = list(grouped.values())
    groups.sort(key=lambda x: (order_rank.get(x["id"], 9), x["name"]))
    for g in groups:
        g["quotas"].sort(key=lambda q: q["windowMinutes"])
    return groups


def fetch_local_antigravity_rpc(now_ts):
    daemon_dir = os.path.join(HOME, ".gemini", "antigravity", "daemon")
    if not os.path.isdir(daemon_dir):
        return None
    ctx = ssl._create_unverified_context()
    files = sorted(glob.glob(os.path.join(daemon_dir, "hub_*.json")))
    for fp in files:
        try:
            with open(fp, "r", encoding="utf-8", errors="ignore") as f:
                d = json.load(f)
        except Exception:
            continue
        pid = d.get("pid")
        token = str(d.get("csrfToken") or "")
        if not token or not is_pid_alive(pid):
            continue
        ls_ver = str(d.get("lsVersion") or "")
        endpoints = []
        if d.get("httpsPort"):
            endpoints.append(("https", int(d["httpsPort"])))
        if d.get("httpPort"):
            endpoints.append(("http", int(d["httpPort"])))

        for scheme, port in endpoints:
            def call(method):
                url = f"{scheme}://127.0.0.1:{port}/exa.language_server_pb.LanguageServerService/{method}"
                req = urllib.request.Request(
                    url,
                    data=b"{}",
                    headers={
                        "Content-Type": "application/json",
                        "x-codeium-csrf-token": token,
                        "Connect-Protocol-Version": "1",
                    },
                    method="POST",
                )
                with urllib.request.urlopen(req, timeout=3, context=ctx if scheme == "https" else None) as r:
                    return json.loads(r.read().decode("utf-8", errors="ignore"))

            try:
                status = call("GetUserStatus")
                us = status.get("userStatus") or {}
                tier_name = str(((us.get("userTier") or {}).get("name") or "")).strip()
                plan_name = str((((us.get("planStatus") or {}).get("planInfo") or {}).get("planName") or "")).strip()
                raw_plan = tier_name or plan_name
                plan = display_plan(raw_plan)
                groups = []
                try:
                    summary = call("RetrieveUserQuotaSummary")
                    groups = parse_quota_groups(summary, now_ts)
                except Exception:
                    pass
                if not groups:
                    # Fallback to clientModelConfigs
                    configs = ((us.get("cascadeModelConfigData") or {}).get("clientModelConfigs") or [])
                    fallback_q = []
                    for mc in configs:
                        qi = mc.get("quotaInfo") or {}
                        frac = qi.get("remainingFraction")
                        if not isinstance(frac, (int, float)):
                            continue
                        clamped = max(0.0, min(1.0, float(frac)))
                        used = (1.0 - clamped) * 100.0
                        riso = qi.get("resetTime")
                        rep = parse_iso_epoch(riso) if isinstance(riso, str) else None
                        lbl = str(mc.get("label") or "Model")
                        fallback_q.append({
                            "id": lbl,
                            "label": lbl,
                            "shortLabel": lbl,
                            "windowMinutes": 999999,
                            "usedPercent": round(used, 2),
                            "remainingPercent": round(100.0 - used, 2),
                            "resetIso": riso if isinstance(riso, str) else None,
                            "resetEpoch": rep,
                            "shortReset": short_reset_zh(rep, now_ts),
                            "resetClock": reset_clock_str(rep),
                            "pace": None,
                        })
                    if fallback_q:
                        groups = [{"id": "gemini", "name": "Gemini", "quotas": fallback_q[:2]}]
                if groups:
                    return {
                        "liveQuota": True,
                        "plan": plan,
                        "tierName": raw_plan or plan,
                        "lsVersion": ls_ver,
                        "source": "Antigravity 本地服务",
                        "status": "已连接",
                        "groups": groups,
                    }
            except Exception:
                continue
    return None


def fetch_agy_cli_fallback(now_ts):
    agy_bin = os.path.join(HOME, ".local", "bin", "agy")
    if not os.path.isfile(agy_bin):
        return None
    try:
        res = subprocess.run(
            [agy_bin, "-p", "/usage"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=15,
            text=True,
        )
        if res.returncode != 0 or not res.stdout.strip():
            return None
        grouped = {}
        for line in res.stdout.splitlines():
            fields = [x.strip() for x in line.split("\t")]
            if len(fields) != 4 or not fields[2].endswith("%"):
                continue
            rem = float(fields[2][:-1])
            used = max(0.0, min(100.0, 100.0 - rem))
            gname = fields[0]
            if gname == "Gemini Models":
                gid, glabel = "gemini", "Gemini"
            elif gname == "Claude and GPT models":
                gid, glabel = "claude", "Claude"
            elif "Argon" in gname:
                gid, glabel = "argon", "Argon"
            else:
                gid, glabel = gname.lower(), gname
            pname = fields[1].lower()
            if "weekly" in pname:
                period, minutes = "每周", 10080
            elif "five hour" in pname:
                period, minutes = "5 小时", 300
            elif "daily" in pname:
                period, minutes = "每日", 1440
            else:
                period, minutes = fields[1], None
            rep = parse_iso_epoch(fields[3])
            grouped.setdefault(gid, {"id": gid, "name": glabel, "quotas": []})["quotas"].append({
                "id": f"{gid}-{minutes or period}",
                "label": f"{glabel} {period}",
                "shortLabel": period,
                "windowMinutes": minutes if minutes is not None else 999999,
                "usedPercent": round(used, 2),
                "remainingPercent": round(100.0 - used, 2),
                "resetIso": fields[3],
                "resetEpoch": rep,
                "shortReset": short_reset_zh(rep, now_ts),
                "resetClock": reset_clock_str(rep),
                "pace": compute_pace(rep, minutes, now_ts),
            })
        if not grouped:
            return None
        order_rank = {"gemini": 0, "argon": 1, "claude": 2}
        groups = sorted(grouped.values(), key=lambda x: (order_rank.get(x["id"], 9), x["name"]))
        for g in groups:
            g["quotas"].sort(key=lambda q: q["windowMinutes"])
        return {
            "liveQuota": True,
            "plan": "",
            "tierName": "",
            "lsVersion": "",
            "source": "Antigravity CLI",
            "status": "已连接",
            "groups": groups,
        }
    except Exception:
        return None


# MARK: - Pricing Engine (Pricing.cs parity)

def normalize_model_key(model):
    val = (model or "").strip().lower()
    if val.startswith("claude-") or val.startswith("anthropic/claude-"):
        val = re.sub(r"(?<=\d)\.(?=\d)", "-", val)
    return val


def load_pricing_table(force_refresh=False):
    os.makedirs(SUPPORT_DIR, exist_ok=True)
    remote = {}
    updated_at = 0
    cached = False

    if os.path.exists(PRICE_CACHE):
        try:
            with open(PRICE_CACHE, "r", encoding="utf-8") as f:
                doc = json.load(f)
            if isinstance(doc.get("models"), dict) and doc["models"]:
                remote = doc["models"]
                updated_at = int(doc.get("updatedAt") or 0)
                cached = True
        except Exception:
            pass

    now = time.time()
    need_fetch = force_refresh or (not remote) or (now - updated_at >= PRICE_REFRESH_INTERVAL)
    if need_fetch:
        try:
            req = urllib.request.Request(
                "https://openrouter.ai/api/v1/models",
                headers={
                    "User-Agent": "BrimDeck/1.4.4",
                    "Accept-Encoding": "gzip",
                },
            )
            with urllib.request.urlopen(req, timeout=12) as resp:
                raw = resp.read()
                if resp.headers.get("Content-Encoding", "").lower() == "gzip":
                    raw = gzip.decompress(raw)
            cat = json.loads(raw.decode("utf-8", errors="ignore"))
            parsed = {}
            for item in cat.get("data") or []:
                mid = str(item.get("id") or "").strip()
                p = item.get("pricing") or {}
                if not mid or "/" not in mid or mid.startswith("~") or ":batch" in mid:
                    continue
                try:
                    pin = float(p["prompt"])
                    pout = float(p["completion"])
                except Exception:
                    continue
                if pin < 0 or pout < 0:
                    continue
                cr = None
                cw = None
                try:
                    if p.get("input_cache_read") is not None:
                        cr = float(p["input_cache_read"])
                except Exception:
                    cr = None
                try:
                    if p.get("input_cache_write") is not None:
                        cw = float(p["input_cache_write"])
                except Exception:
                    cw = None
                parsed[normalize_model_key(mid)] = {
                    "id": mid,
                    "in": pin,
                    "out": pout,
                    "cr": cr,
                    "cw": cw,
                }
            if parsed:
                # Slim cache to relevant AI coding model vendors for instant <5ms cold loads
                keep_prefixes = ("google/", "anthropic/", "openai/", "deepseek/", "x-ai/", "moonshotai/")
                slim = {k: v for k, v in parsed.items() if k.startswith(keep_prefixes)}
                remote = slim if slim else parsed
                updated_at = int(time.time())
                cached = False
                tmp = PRICE_CACHE + ".tmp"
                with open(tmp, "w", encoding="utf-8") as f:
                    json.dump({"updatedAt": updated_at, "models": remote}, f)
                os.replace(tmp, PRICE_CACHE)
        except Exception:
            pass

    # Merge built-ins (always fallback for missing models) + remote (live OpenRouter overrides)
    merged = dict(BUILTIN_PRICES)
    merged.update(remote)

    # Build bare-name lookup table
    lookup = {}
    bare_counts = {}
    for k, v in merged.items():
        lookup[k] = v
        if "/" in k:
            bare = k.split("/", 1)[1]
            bare_counts[bare] = bare_counts.get(bare, 0) + 1
    for k, v in merged.items():
        if "/" in k:
            bare = k.split("/", 1)[1]
            if bare_counts.get(bare) == 1 and bare not in lookup:
                lookup[bare] = v

    return lookup, updated_at, cached


def match_model_price(lookup, display_name, price_model):
    # Try exact, normalized, Gemini aliases, and Antigravity suffix stripping
    candidates = []
    if price_model:
        candidates.append(price_model)
    if display_name and display_name != price_model:
        candidates.append(display_name)

    for raw in candidates:
        k = normalize_model_key(raw)
        if not k:
            continue
        if k in lookup:
            return lookup[k]
        if k in ("gemini-4-helium", "google/gemini-4-helium"):
            if "google/gemini-helium" in lookup:
                return lookup["google/gemini-helium"]
        # Strip vendor if needed & match longest prefix ending at '-'
        vendor = ""
        rest = k
        if "/" in k:
            vendor, rest = k.split("/", 1)
            vendor += "/"
        parts = rest.split("-")
        for L in range(len(parts) - 1, 1, -1):
            if not parts[L] or parts[L][0].isdigit():
                continue
            cand = vendor + "-".join(parts[:L])
            if cand in lookup:
                return lookup[cand]
            if (cand + "-preview") in lookup:
                return lookup[cand + "-preview"]
            # Try bare without vendor
            bare_cand = "-".join(parts[:L])
            if bare_cand in lookup:
                return lookup[bare_cand]
            if (bare_cand + "-preview") in lookup:
                return lookup[bare_cand + "-preview"]
        # Short alias fallback e.g. "Gemini Neon (High)" -> "gemini-neon"
        m = re.match(r"^gemini[ -]([a-z]+)(?:\s*\((?:low|medium|high|xhigh)\)|-(?:low|medium|high|xhigh))?$", k)
        if m:
            fam = m.group(1)
            direct = f"google/gemini-{fam}"
            if direct in lookup:
                return lookup[direct]
            pat = re.compile(rf"^google/gemini-(\d+(?:\.\d+)*)-{re.escape(fam)}$")
            matches = [(id_k, pat.match(id_k).group(1)) for id_k in lookup if pat.match(id_k)]
            if matches:
                matches.sort(key=lambda x: tuple(int(p) for p in x[1].split(".")), reverse=True)
                return lookup[matches[0][0]]
    return None


def step_cost_usd(price, inp, cw, cr, outp):
    if not price:
        return None
    p_in = price["in"]
    p_out = price["out"]
    p_cr = price["cr"] if price.get("cr") is not None else 0.0
    p_cw = price["cw"] if price.get("cw") is not None else p_in
    return inp * p_in + outp * p_out + cr * p_cr + cw * p_cw


# MARK: - Antigravity Protobuf Extraction (AntigravityUsage.cs parity)

def try_varint(buf, i):
    val = 0
    shift = 0
    n = len(buf)
    while shift < 64 and i < n:
        b = buf[i]
        i += 1
        val |= (b & 0x7F) << shift
        if b < 0x80:
            return val, i
        shift += 7
    return None, i


def iter_pb_fields(buf):
    i = 0
    n = len(buf)
    while i < n:
        key, i = try_varint(buf, i)
        if key is None:
            break
        num = key >> 3
        wire = key & 7
        if wire == 0:
            v, i = try_varint(buf, i)
            if v is None:
                break
            yield num, 0, v
        elif wire == 1:
            if i + 8 > n:
                break
            i += 8
            yield num, 1, None
        elif wire == 2:
            sz, i = try_varint(buf, i)
            if sz is None or i + sz > n:
                break
            chunk = buf[i:i + sz]
            i += sz
            yield num, 2, chunk
        elif wire == 5:
            if i + 4 > n:
                break
            i += 4
            yield num, 5, None
        else:
            break


def ag_model_name(resp, disp):
    disp = (disp or "").strip()
    resp = (resp or "").strip()
    if not disp:
        return (resp, None) if resp else None
    price = resp if (resp and resp != disp) else None
    if price and not price.lower().endswith("-orchestrator") and not price.lower().endswith("-worker-agy"):
        return (disp, price)
    m = re.match(r"^([^()]+?)\s*\(([^()]+)\)$", disp)
    if m:
        outer, inner = m.group(1).strip(), m.group(2).strip()
        if outer.lower().startswith("gemini "):
            price = re.sub(r"\s+", "-", outer.lower())
        elif inner.lower().startswith("gemini "):
            price = re.sub(r"\s+", "-", inner.lower())
        elif not any(c.isdigit() for c in outer) and re.match(r"^[A-Za-z]+$", inner):
            price = inner.lower()
    return (disp, price)


def parse_ag_db(db_path):
    con = sqlite3.connect(f"file:{db_path}?mode=ro&immutable=1", uri=True, timeout=2)
    models = {}
    by_enum = {}
    try:
        for (blob,) in con.execute("SELECT data FROM gen_metadata WHERE data IS NOT NULL"):
            chat = None
            for fn, w, v in iter_pb_fields(blob):
                if fn == 1 and w == 2:
                    chat = v
                    break
            if not chat:
                continue
            usage = resp = disp = b""
            for fn, w, v in iter_pb_fields(chat):
                if w != 2:
                    continue
                if fn == 4 and not usage:
                    usage = v
                elif fn == 19 and not resp:
                    resp = v
                elif fn == 21 and not disp:
                    disp = v
            nm = ag_model_name(resp.decode("utf-8", "ignore"), disp.decode("utf-8", "ignore"))
            if not nm:
                continue
            menum = None
            mid = ""
            for fn, w, v in iter_pb_fields(usage):
                if fn == 1 and w == 0 and menum is None:
                    menum = v
                elif fn == 7 and w == 2 and not mid:
                    mid = v.decode("utf-8", "ignore")
            if mid:
                models[mid] = nm
            if menum is not None and menum not in by_enum:
                by_enum[menum] = nm
    except Exception:
        pass

    steps = []
    try:
        for (meta,) in con.execute("SELECT metadata FROM steps WHERE metadata IS NOT NULL"):
            created = usage = b""
            for fn, w, v in iter_pb_fields(meta):
                if w != 2:
                    continue
                if fn == 1 and not created:
                    created = v
                elif fn == 9 and not usage:
                    usage = v
            if not usage or not created:
                continue
            unix = None
            for fn, w, v in iter_pb_fields(created):
                if fn == 1 and w == 0:
                    unix = int(v)
                    break
            if unix is None:
                continue
            menum = None
            inp = outp = cw = cr = 0
            mid = ""
            for fn, w, v in iter_pb_fields(usage):
                if w == 0:
                    if fn == 1 and menum is None:
                        menum = v
                    elif fn == 2 and inp == 0:
                        inp = int(v)
                    elif fn == 3 and outp == 0:
                        outp = int(v)
                    elif fn == 4 and cw == 0:
                        cw = int(v)
                    elif fn == 5 and cr == 0:
                        cr = int(v)
                elif w == 2 and fn == 7 and not mid:
                    mid = v.decode("utf-8", "ignore")
            if not mid:
                continue
            total = inp + cw + cr + outp
            if total <= 0:
                continue
            nm = models.get(mid) or (by_enum.get(menum) if menum is not None else None)
            steps.append([mid, unix, nm[0] if nm else "", nm[1] if nm else "", inp, cw, cr, outp])
    finally:
        con.close()
    return steps


def load_all_ag_steps():
    os.makedirs(SUPPORT_DIR, exist_ok=True)
    cache = {}
    if os.path.exists(STEPS_CACHE):
        try:
            with open(STEPS_CACHE, "r", encoding="utf-8") as f:
                raw = json.load(f)
            if isinstance(raw, dict):
                cache = raw
        except Exception:
            cache = {}

    folders = [
        os.path.join(HOME, ".gemini", "antigravity", "conversations"),
        os.path.join(HOME, ".gemini", "antigravity-cli", "conversations"),
    ]
    visited = set()
    dirty = False
    for folder in folders:
        if not os.path.isdir(folder):
            continue
        for db in glob.glob(os.path.join(folder, "*.db")):
            visited.add(db)
            try:
                st = os.stat(db)
                mtime = st.st_mtime
                size = st.st_size
                wal = db + "-wal"
                if os.path.exists(wal):
                    wst = os.stat(wal)
                    if wst.st_mtime > mtime:
                        mtime = wst.st_mtime
                    size += wst.st_size
                mtime_key = round(mtime, 3)
            except Exception:
                continue
            item = cache.get(db)
            if item and item.get("m") == mtime_key and item.get("s") == size and isinstance(item.get("e"), list):
                continue
            try:
                steps = parse_ag_db(db)
                cache[db] = {"m": mtime_key, "s": size, "e": steps}
                dirty = True
            except Exception:
                pass

    for stale in [k for k in list(cache.keys()) if k not in visited]:
        del cache[stale]
        dirty = True

    if dirty:
        try:
            tmp = STEPS_CACHE + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump(cache, f)
            os.replace(tmp, STEPS_CACHE)
        except Exception:
            pass

    # Deduplicate across all DBs by message id
    dedup = {}
    for db_path, item in cache.items():
        for st in item.get("e") or []:
            mid = st[0]
            if mid not in dedup:
                dedup[mid] = (st, db_path)
    return list(dedup.values()), len(visited)


def aggregate_period(step_rows, lookup, start_ts, end_ts):
    inp = cw = cr = outp = 0
    cost = 0.0
    unpriced = 0
    sessions = set()
    by_model = {}

    for st, db_path in step_rows:
        _, unix, disp, pm, s_in, s_cw, s_cr, s_out = st
        if unix < start_ts or unix > end_ts:
            continue
        sessions.add(db_path)
        s_tot = s_in + s_cw + s_cr + s_out
        inp += s_in
        cw += s_cw
        cr += s_cr
        outp += s_out

        pr = match_model_price(lookup, disp, pm)
        c = step_cost_usd(pr, s_in, s_cw, s_cr, s_out)
        if c is None:
            unpriced += 1
        else:
            cost += c

        key = disp or pm or "Unknown"
        row = by_model.get(key)
        if row is None:
            row = {
                "model": key,
                "priceModel": (pr["id"] if pr else (pm or key)),
                "input": 0,
                "cacheWrite": 0,
                "cacheRead": 0,
                "output": 0,
                "total": 0,
                "costUsd": 0.0,
                "unpriced": 0,
                "priceInM": round(pr["in"] * 1e6, 4) if pr else None,
                "priceOutM": round(pr["out"] * 1e6, 4) if pr else None,
                "priceCacheReadM": round((pr["cr"] or 0.0) * 1e6, 4) if pr else None,
                "priceCacheWriteM": round((pr["cw"] if (pr and pr.get("cw") is not None) else (pr["in"] if pr else 0.0)) * 1e6, 4) if pr else None,
            }
            by_model[key] = row
        row["input"] += s_in
        row["cacheWrite"] += s_cw
        row["cacheRead"] += s_cr
        row["output"] += s_out
        row["total"] += s_tot
        if c is None:
            row["unpriced"] += 1
        else:
            row["costUsd"] += c

    total = inp + cw + cr + outp
    model_list = list(by_model.values())
    for row in model_list:
        row["share"] = round((row["total"] / total) * 100.0, 1) if total > 0 else 0.0
        row["costUsd"] = round(row["costUsd"], 4)
    model_list.sort(key=lambda r: (r["costUsd"], r["total"]), reverse=True)

    summary = {
        "input": inp,
        "cacheWrite": cw,
        "cacheRead": cr,
        "output": outp,
        "total": total,
        "costUsd": round(cost, 4),
        "unpriced": unpriced,
        "sessions": len(sessions),
    }
    return summary, model_list


def build_trends(step_rows, lookup, now_dt):
    # Today hourly (24 buckets: 00:00..23:00)
    today_start = now_dt.replace(hour=0, minute=0, second=0, microsecond=0)
    t_start_ts = today_start.timestamp()
    today_hourly = []
    for h in range(24):
        dt = today_start + datetime.timedelta(hours=h)
        today_hourly.append({
            "label": f"{h:02d}:00",
            "fullLabel": dt.strftime("%Y-%m-%d %H:00"),
            "tokens": 0,
            "costUsd": 0.0,
            "unpriced": 0,
        })

    # Daily buckets helper
    def make_daily(num_days):
        base = today_start - datetime.timedelta(days=num_days - 1)
        arr = []
        for i in range(num_days):
            dt = base + datetime.timedelta(days=i)
            arr.append({
                "label": dt.strftime("%m-%d"),
                "fullLabel": dt.strftime("%Y-%m-%d"),
                "tokens": 0,
                "costUsd": 0.0,
                "unpriced": 0,
            })
        return base.timestamp(), arr

    w_start_ts, week_daily = make_daily(7)
    m_start_ts, month_daily = make_daily(30)

    # Pre-cache matched prices per model key for speed
    price_memo = {}

    for st, _ in step_rows:
        _, unix, disp, pm, s_in, s_cw, s_cr, s_out = st
        if unix < m_start_ts or unix > now_dt.timestamp() + 60:
            continue
        mk = (disp, pm)
        if mk not in price_memo:
            price_memo[mk] = match_model_price(lookup, disp, pm)
        pr = price_memo[mk]
        c = step_cost_usd(pr, s_in, s_cw, s_cr, s_out)
        tot = s_in + s_cw + s_cr + s_out

        # Month daily
        mi = int((unix - m_start_ts) // 86400)
        if 0 <= mi < 30:
            month_daily[mi]["tokens"] += tot
            if c is None:
                month_daily[mi]["unpriced"] += 1
            else:
                month_daily[mi]["costUsd"] += c
        # Week daily
        wi = int((unix - w_start_ts) // 86400)
        if 0 <= wi < 7:
            week_daily[wi]["tokens"] += tot
            if c is None:
                week_daily[wi]["unpriced"] += 1
            else:
                week_daily[wi]["costUsd"] += c
        # Today hourly
        if unix >= t_start_ts:
            hi = int((unix - t_start_ts) // 3600)
            if 0 <= hi < 24:
                today_hourly[hi]["tokens"] += tot
                if c is None:
                    today_hourly[hi]["unpriced"] += 1
                else:
                    today_hourly[hi]["costUsd"] += c

    for arr in (today_hourly, week_daily, month_daily):
        for pt in arr:
            pt["costUsd"] = round(pt["costUsd"], 4)

    return {
        "todayHourly": today_hourly,
        "weekDaily": week_daily,
        "monthDaily": month_daily,
    }


def cmd_antigravity(force_price=False):
    now_dt = datetime.datetime.now()
    now_ts = now_dt.timestamp()

    # 1. Live quotas via local RPC (or CLI fallback)
    quota_info = fetch_local_antigravity_rpc(now_ts)
    if quota_info is None:
        quota_info = fetch_agy_cli_fallback(now_ts)
    if quota_info is None:
        quota_info = {
            "liveQuota": False,
            "plan": "",
            "tierName": "",
            "lsVersion": "",
            "source": "本地记录",
            "status": "未检测到运行中的 Antigravity 服务",
            "groups": [],
        }

    # 2. Local protobuf step tokens + USD pricing
    lookup, pricing_updated_at, pricing_cached = load_pricing_table(force_refresh=force_price)
    step_rows, session_count = load_all_ag_steps()

    today_start = now_dt.replace(hour=0, minute=0, second=0, microsecond=0)
    t_ts = today_start.timestamp()
    w_ts = (today_start - datetime.timedelta(days=6)).timestamp()
    m_ts = (today_start - datetime.timedelta(days=29)).timestamp()

    sum_today, mod_today = aggregate_period(step_rows, lookup, t_ts, now_ts + 60)
    sum_week, mod_week = aggregate_period(step_rows, lookup, w_ts, now_ts + 60)
    sum_month, mod_month = aggregate_period(step_rows, lookup, m_ts, now_ts + 60)
    trends = build_trends(step_rows, lookup, now_dt)

    out = {
        "updatedAt": int(now_ts),
        "liveQuota": quota_info["liveQuota"],
        "plan": quota_info["plan"],
        "tierName": quota_info["tierName"],
        "lsVersion": quota_info["lsVersion"],
        "source": quota_info["source"],
        "status": quota_info["status"],
        "pricingUpdatedAt": pricing_updated_at,
        "pricingCached": pricing_cached,
        "sessionCount": session_count,
        "groups": quota_info["groups"],
        "summaries": {
            "today": sum_today,
            "week": sum_week,
            "month": sum_month,
        },
        "models": {
            "today": mod_today,
            "week": mod_week,
            "month": mod_month,
        },
        "trends": trends,
    }
    print(json.dumps(out, ensure_ascii=False))


# MARK: - Music & Weather

def run_osascript(script):
    try:
        res = subprocess.run(
            ["osascript", "-e", script],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=2.5,
            text=True,
        )
        if res.returncode == 0:
            return res.stdout.strip()
    except Exception:
        pass
    return ""


def cmd_music():
    if pgrep_alive("/Music.app/Contents/MacOS/Music"):
        out = run_osascript(
            'tell application "Music" to if player state is playing then return "playing||" & name of current track & "||" & artist of current track else if player state is paused then return "paused||" & name of current track & "||" & artist of current track else return "stopped||||"'
        )
        if out and "||" in out:
            parts = out.split("||", 2)
            state, title, artist = parts[0], parts[1], parts[2]
            if title:
                print(json.dumps({
                    "app": "Apple Music",
                    "playing": state == "playing",
                    "title": title,
                    "artist": artist or "Apple Music",
                    "available": True,
                }, ensure_ascii=False))
                return

    if pgrep_alive("NeteaseMusic"):
        win = run_osascript(
            'tell application "System Events" to tell process "NeteaseMusic" to if (count of windows) > 0 then return name of front window'
        )
        title = win.strip() if win and win.strip() not in ("", "网易云音乐", "NeteaseMusic") else "网易云音乐已打开"
        artist = "NeteaseMusic"
        if " - " in title:
            t_parts = title.rsplit(" - ", 1)
            title, artist = t_parts[0].strip(), t_parts[1].strip()
        print(json.dumps({
            "app": "网易云音乐",
            "playing": False,
            "title": title,
            "artist": artist,
            "available": True,
        }, ensure_ascii=False))
        return

    print(json.dumps({
        "app": "",
        "playing": False,
        "title": "暂无正在播放的音乐",
        "artist": "支持网易云音乐与 Apple Music",
        "available": False,
    }, ensure_ascii=False))


def cmd_music_ctrl(action):
    if pgrep_alive("/Music.app/Contents/MacOS/Music"):
        mapping = {
            "playpause": 'tell application "Music" to playpause',
            "next": 'tell application "Music" to next track',
            "prev": 'tell application "Music" to previous track',
        }
        if action in mapping:
            run_osascript(mapping[action])
            print(json.dumps({"ok": True, "app": "Music"}))
            return

    if pgrep_alive("NeteaseMusic"):
        key_map = {
            "playpause": 'tell application "System Events" to tell process "NeteaseMusic" to keystroke space',
            "next": 'tell application "System Events" to tell process "NeteaseMusic" to key code 124 using {command down}',
            "prev": 'tell application "System Events" to tell process "NeteaseMusic" to key code 123 using {command down}',
        }
        if action in key_map:
            run_osascript('tell application "NeteaseMusic" to activate')
            time.sleep(0.15)
            run_osascript(key_map[action])
            print(json.dumps({"ok": True, "app": "NeteaseMusic"}))
            return

    print(json.dumps({"ok": False}))


WMO_MAP = {
    0: ("晴", "sun.max.fill"),
    1: ("大部晴朗", "sun.max.fill"),
    2: ("多云", "cloud.sun.fill"),
    3: ("阴", "cloud.fill"),
    45: ("雾", "cloud.fog.fill"),
    48: ("雾凇", "cloud.fog.fill"),
    51: ("毛毛雨", "cloud.drizzle.fill"),
    53: ("小雨", "cloud.drizzle.fill"),
    55: ("中雨", "cloud.rain.fill"),
    61: ("小雨", "cloud.rain.fill"),
    63: ("中雨", "cloud.rain.fill"),
    65: ("大雨", "cloud.heavyrain.fill"),
    71: ("小雪", "cloud.snow.fill"),
    73: ("中雪", "cloud.snow.fill"),
    75: ("大雪", "cloud.snow.fill"),
    80: ("阵雨", "cloud.rain.fill"),
    81: ("强阵雨", "cloud.heavyrain.fill"),
    82: ("暴雨", "cloud.heavyrain.fill"),
    95: ("雷阵雨", "cloud.bolt.rain.fill"),
    96: ("雷阵雨冰雹", "cloud.bolt.rain.fill"),
    99: ("强雷暴", "cloud.bolt.rain.fill"),
}


def http_get_json(url, timeout=5):
    req = urllib.request.Request(url, headers={"User-Agent": "BrimDeckMac/1.4.4"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8", errors="ignore"))


def cmd_weather(city):
    city = (city or "Beijing").strip()
    os.makedirs(SUPPORT_DIR, exist_ok=True)
    try:
        geo_url = "https://geocoding-api.open-meteo.com/v1/search?name=" + urllib.parse.quote(city) + "&count=1&language=zh&format=json"
        geo = http_get_json(geo_url, timeout=5)
        results = geo.get("results") or []
        if not results:
            raise ValueError("city not found")
        loc = results[0]
        lat = loc["latitude"]
        lon = loc["longitude"]
        display_name = loc.get("name") or city
        admin = loc.get("admin1") or loc.get("country") or ""

        fc_url = (
            f"https://api.open-meteo.com/v1/forecast?latitude={lat}&longitude={lon}"
            "&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m,wind_direction_10m,apparent_temperature,surface_pressure"
            "&hourly=temperature_2m,precipitation_probability,weather_code"
            "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_probability_max"
            "&timezone=auto&forecast_days=5"
        )
        fc = http_get_json(fc_url, timeout=5)
        cur = fc.get("current") or {}
        code = int(cur.get("weather_code", 0) or 0)
        cond, icon = WMO_MAP.get(code, ("多云", "cloud.sun.fill"))

        wind_kmh = round(float(cur.get("wind_speed_10m", 0) or 0), 1)
        wind_deg = float(cur.get("wind_direction_10m", 0) or 0)
        dirs = ["北", "东北", "东", "东南", "南", "西南", "西", "西北"]
        wind_dir = dirs[int((wind_deg + 22.5) // 45) % 8]
        # Beaufort scale from km/h
        bf_thresholds = [1, 6, 12, 20, 29, 39, 50, 62, 75, 89, 103, 118]
        bf = 0
        for th in bf_thresholds:
            if wind_kmh >= th:
                bf += 1
        wind_label = f"{wind_dir} {bf} 级"

        pressure_hpa = int(round(float(cur.get("surface_pressure", 0) or 0)))

        daily = fc.get("daily") or {}
        dates = daily.get("time") or []
        codes = daily.get("weather_code") or []
        maxs = daily.get("temperature_2m_max") or []
        mins = daily.get("temperature_2m_min") or []
        sunrises = daily.get("sunrise") or []
        sunsets = daily.get("sunset") or []
        uvs = daily.get("uv_index_max") or []
        days = []
        week_labels = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        for i in range(min(5, len(dates))):
            dcode = int(codes[i] or 0) if i < len(codes) else 0
            dcond, dicon = WMO_MAP.get(dcode, ("晴", "sun.max.fill"))
            label = "今天" if i == 0 else ("明天" if i == 1 else dates[i][5:])
            try:
                if i >= 2:
                    dt = datetime.date.fromisoformat(dates[i])
                    label = week_labels[dt.weekday()]
            except Exception:
                pass
            days.append({
                "label": label,
                "condition": dcond,
                "icon": dicon,
                "high": round(float(maxs[i])) if i < len(maxs) else 0,
                "low": round(float(mins[i])) if i < len(mins) else 0,
            })

        today_high = days[0]["high"] if days else round(float(cur.get("temperature_2m", 0)))
        today_low = days[0]["low"] if days else round(float(cur.get("temperature_2m", 0)))
        sunrise = sunrises[0][11:16] if sunrises and len(str(sunrises[0])) >= 16 else ""
        sunset = sunsets[0][11:16] if sunsets and len(str(sunsets[0])) >= 16 else ""
        uv_index = round(float(uvs[0]), 1) if uvs and uvs[0] is not None else 0.0

        hourly = fc.get("hourly") or {}
        h_times = hourly.get("time") or []
        h_temps = hourly.get("temperature_2m") or []
        h_probs = hourly.get("precipitation_probability") or []
        h_codes = hourly.get("weather_code") or []
        cur_hour_prefix = str(cur.get("time") or "")[:13]
        cur_idx = 0
        if cur_hour_prefix:
            for idx, t in enumerate(h_times):
                if str(t)[:13] == cur_hour_prefix:
                    cur_idx = idx
                    break
        hours = []
        for offset in range(10):
            idx = cur_idx + offset
            if idx >= len(h_times):
                break
            t_str = str(h_times[idx])
            try:
                hr = int(t_str[11:13])
                h_label = f"{hr}时"
            except Exception:
                h_label = t_str[-5:]
            hcode = int(h_codes[idx] or 0) if idx < len(h_codes) and h_codes[idx] is not None else 0
            _, hicon = WMO_MAP.get(hcode, ("多云", "cloud.sun.fill"))
            htemp = round(float(h_temps[idx])) if idx < len(h_temps) and h_temps[idx] is not None else 0
            hprob = int(round(float(h_probs[idx] or 0))) if idx < len(h_probs) and h_probs[idx] is not None else 0
            hours.append({
                "label": h_label,
                "temp": htemp,
                "precipProb": max(0, min(100, hprob)),
                "icon": hicon,
                "isCurrent": offset == 0,
            })

        # Friendly precipitation summary
        precip_summary = "未来 2 小时无明显降水"
        for i, h in enumerate(hours[:6]):
            if h["precipProb"] >= 30:
                if i == 0:
                    precip_summary = f"当前可能有降水（{h['precipProb']}%）"
                else:
                    precip_summary = f"约 {i} 小时后可能有降水（{h['precipProb']}%）"
                break

        result = {
            "city": display_name,
            "admin": admin,
            "query": city,
            "temp": round(float(cur.get("temperature_2m", 0))),
            "feelsLike": round(float(cur.get("apparent_temperature", cur.get("temperature_2m", 0)))),
            "todayLow": today_low,
            "todayHigh": today_high,
            "humidity": int(round(float(cur.get("relative_humidity_2m", 0)))),
            "windKmh": wind_kmh,
            "windLabel": wind_label,
            "sunrise": sunrise,
            "sunset": sunset,
            "uvIndex": uv_index,
            "pressureHpa": pressure_hpa,
            "precipSummary": precip_summary,
            "condition": cond,
            "icon": icon,
            "hours": hours,
            "days": days,
            "updatedAt": int(time.time()),
            "cached": False,
        }
        with open(WEATHER_CACHE, "w", encoding="utf-8") as f:
            json.dump(result, f, ensure_ascii=False)
        print(json.dumps(result, ensure_ascii=False))
    except Exception as e:
        if os.path.exists(WEATHER_CACHE):
            try:
                with open(WEATHER_CACHE, "r", encoding="utf-8") as f:
                    cached = json.load(f)
                cached["cached"] = True
                print(json.dumps(cached, ensure_ascii=False))
                return
            except Exception:
                pass
        print(json.dumps({
            "city": city,
            "admin": "",
            "query": city,
            "temp": 0,
            "feelsLike": 0,
            "todayLow": 0,
            "todayHigh": 0,
            "humidity": 0,
            "windKmh": 0,
            "windLabel": "—",
            "sunrise": "",
            "sunset": "",
            "uvIndex": 0,
            "pressureHpa": 0,
            "precipSummary": "暂无法获取天气",
            "condition": "暂无法获取天气",
            "icon": "cloud.slash.fill",
            "hours": [],
            "days": [],
            "updatedAt": int(time.time()),
            "cached": False,
            "error": str(e),
        }, ensure_ascii=False))


# MARK: - Devices (Internal Battery + Wireless HID + Bluetooth)

def classify_device_kind(name, has_buds=False):
    n = (name or "").lower()
    if has_buds or "airpods" in n or "earbud" in n or "buds" in n:
        return "airpods"
    if any(k in n for k in ("headphone", "headset", "wh-", "beats", "arctis", "bose", "sony", "耳机", "耳麦")):
        return "headset"
    if any(k in n for k in ("mouse", "mx master", "mx anywhere", "deathadder", "viper", "鼠标")):
        return "mouse"
    if any(k in n for k in ("trackpad", "触控板")):
        return "trackpad"
    if any(k in n for k in ("keyboard", "keychron", "nuphy", "键盘")):
        return "keyboard"
    if any(k in n for k in ("controller", "xbox", "dualsense", "dualshock", "gamepad", "joy-con", "手柄")):
        return "controller"
    if any(k in n for k in ("pencil", "pen", "stylus", "触控笔")):
        return "pen"
    return "other"


def _parse_pct(val):
    if val is None:
        return None
    m = re.search(r"(\d+)", str(val))
    if not m:
        return None
    return max(0, min(100, int(m.group(1))))


def cmd_devices():
    devices = []
    seen_names = set()
    bluetooth_on = True

    # 1. Built-in laptop battery (pmset + ioreg AppleSmartBattery)
    try:
        pm = subprocess.check_output(["pmset", "-g", "batt"], stderr=subprocess.DEVNULL, timeout=2.0).decode("utf-8", "ignore")
    except Exception:
        pm = ""

    pm_pct = None
    pm_charging = False
    pm_external = "AC Power" in pm
    pm_rem = ""
    if "InternalBattery" in pm:
        m = re.search(r"(\d+)%", pm)
        if m:
            pm_pct = int(m.group(1))
        pm_charging = bool(re.search(r"\bcharging\b", pm, re.I)) and not bool(re.search(r"\bdischarging\b", pm, re.I))
        rm = re.search(r"(\d+):(\d+)\s+remaining", pm, re.I)
        if rm:
            hh, mm = int(rm.group(1)), int(rm.group(2))
            if hh > 0:
                pm_rem = f"{hh} 小时 {mm} 分"
            else:
                pm_rem = f"{mm} 分钟"

    try:
        sb = subprocess.check_output(["ioreg", "-r", "-l", "-c", "AppleSmartBattery"], stderr=subprocess.DEVNULL, timeout=2.0).decode("utf-8", "ignore")
    except Exception:
        sb = ""

    if sb or pm_pct is not None:
        cur_cap = max_cap = des_cap = cycles = None
        temp_c = None
        is_charging = pm_charging
        ext_conn = pm_external

        for line in sb.splitlines():
            m = re.search(r'"(CurrentCapacity|MaxCapacity|DesignCapacity|CycleCount|Temperature|IsCharging|ExternalConnected)"\s*=\s*(.+)$', line)
            if not m:
                continue
            k, v = m.group(1), m.group(2).strip()
            if k == "CurrentCapacity" and cur_cap is None:
                try:
                    cur_cap = int(v)
                except Exception:
                    pass
            elif k == "MaxCapacity" and max_cap is None:
                try:
                    max_cap = int(v)
                except Exception:
                    pass
            elif k == "DesignCapacity" and des_cap is None:
                try:
                    des_cap = int(v)
                except Exception:
                    pass
            elif k == "CycleCount" and cycles is None:
                try:
                    cycles = int(v)
                except Exception:
                    pass
            elif k == "Temperature" and temp_c is None:
                try:
                    t = int(v)
                    if 0 < t < 10000:
                        temp_c = round(t / 100.0, 1)
                except Exception:
                    pass
            elif k == "IsCharging":
                is_charging = v.lower() in ("yes", "true", "1")
            elif k == "ExternalConnected":
                ext_conn = v.lower() in ("yes", "true", "1")

        pct = pm_pct
        if pct is None and cur_cap is not None and max_cap and max_cap > 0:
            pct = max(0, min(100, int(round(cur_cap * 100.0 / max_cap))))

        if pct is not None:
            if is_charging:
                detail = f"充电中 · 约 {pm_rem}" if pm_rem else "充电中"
            elif ext_conn:
                detail = "已接电源"
            else:
                detail = f"剩余约 {pm_rem}" if pm_rem else "使用电池"

            parts = []
            if max_cap and des_cap and des_cap > 0:
                health = min(100, int(round(max_cap * 100.0 / des_cap)))
                parts.append(f"健康度 {health}%")
            if cycles is not None:
                parts.append(f"{cycles} 循环")
            if temp_c is not None:
                parts.append(f"{temp_c:.1f}°C")
            sub_detail = " · ".join(parts)

            devices.append({
                "id": "internal-battery",
                "name": "本机电池",
                "kind": "laptop",
                "percent": pct,
                "charging": bool(is_charging),
                "externalPower": bool(ext_conn),
                "detail": detail,
                "subDetail": sub_detail,
                "source": "Built-in",
            })

    # 2. Wireless HID battery devices (AppleDeviceManagementHIDEventService)
    try:
        hid = subprocess.check_output(["ioreg", "-r", "-l", "-c", "AppleDeviceManagementHIDEventService"], stderr=subprocess.DEVNULL, timeout=2.5).decode("utf-8", "ignore")
        blocks = hid.split("+-o ")
        for blk in blocks:
            pm = re.search(r'"BatteryPercent"\s*=\s*(\d+)', blk)
            if not pm:
                continue
            pct = max(0, min(100, int(pm.group(1))))
            nm = re.search(r'"Product"\s*=\s*"([^"]+)"', blk)
            tr = re.search(r'"Transport"\s*=\s*"([^"]+)"', blk)
            name = nm.group(1).strip() if nm else "无线外设"
            transport = tr.group(1).strip() if tr else ""
            if name.lower() in seen_names:
                continue
            seen_names.add(name.lower())
            detail = "蓝牙" if "bluetooth" in transport.lower() else ("无线接收器" if "usb" in transport.lower() else (transport or "无线连接"))
            devices.append({
                "id": f"hid-{re.sub(r'[^a-z0-9]+', '-', name.lower()).strip('-')}",
                "name": name,
                "kind": classify_device_kind(name),
                "percent": pct,
                "charging": False,
                "externalPower": False,
                "detail": detail,
                "subDetail": "",
                "source": "HID",
            })
    except Exception:
        pass

    # 3. Connected Bluetooth devices (system_profiler SPBluetoothDataType -json)
    try:
        bt_raw = subprocess.check_output(["system_profiler", "SPBluetoothDataType", "-json"], stderr=subprocess.DEVNULL, timeout=4.0).decode("utf-8", "ignore")
        bt = json.loads(bt_raw)
        entries = bt.get("SPBluetoothDataType") or []
        for ent in entries:
            props = ent.get("controller_properties") or {}
            state = str(props.get("controller_state") or "").lower()
            if state:
                bluetooth_on = state in ("attrib_on", "on", "true", "enabled")
            for dev_wrap in (ent.get("device_connected") or []):
                if not isinstance(dev_wrap, dict):
                    continue
                for name, info in dev_wrap.items():
                    if not isinstance(info, dict):
                        continue
                    main_pct = _parse_pct(info.get("device_batteryLevelMain"))
                    left_pct = _parse_pct(info.get("device_batteryLevelLeft"))
                    right_pct = _parse_pct(info.get("device_batteryLevelRight"))
                    case_pct = _parse_pct(info.get("device_batteryLevelCase"))
                    has_buds = left_pct is not None or right_pct is not None
                    if main_pct is None and not has_buds and case_pct is None:
                        continue
                    if name.lower() in seen_names:
                        continue
                    seen_names.add(name.lower())
                    if main_pct is not None:
                        pct = main_pct
                    elif has_buds:
                        vals = [v for v in (left_pct, right_pct) if v is not None]
                        pct = min(vals) if vals else 0
                    else:
                        pct = case_pct or 0
                    d_parts = []
                    if left_pct is not None:
                        d_parts.append(f"左 {left_pct}%")
                    if right_pct is not None:
                        d_parts.append(f"右 {right_pct}%")
                    if case_pct is not None:
                        d_parts.append(f"盒 {case_pct}%")
                    detail = " ".join(d_parts) if d_parts else "蓝牙"
                    devices.append({
                        "id": f"bt-{re.sub(r'[^a-z0-9]+', '-', name.lower()).strip('-')}",
                        "name": name,
                        "kind": classify_device_kind(name, has_buds=has_buds),
                        "percent": pct,
                        "charging": False,
                        "externalPower": False,
                        "detail": detail,
                        "subDetail": str(info.get("device_minorType") or ""),
                        "source": "Bluetooth",
                    })
    except Exception:
        pass

    print(json.dumps({
        "updatedAt": int(time.time()),
        "bluetoothOn": bluetooth_on,
        "devices": devices,
    }, ensure_ascii=False))


# MARK: - macOS Notification Center Reader (read-only)

FRIENDLY_APP_NAMES = {
    "com.google.antigravity": "Antigravity",
    "com.apple.mobilesms": "信息",
    "com.apple.mail": "邮件",
    "com.apple.reminders": "提醒事项",
    "com.apple.ical": "日历",
    "com.apple.facetime": "FaceTime",
    "com.apple.controlcenter.notifications.focus": "专注模式",
    "com.apple.systempreferences": "系统设置",
    "com.apple.appstore": "App Store",
    "com.tencent.xinwechat": "微信",
    "com.tencent.qq": "QQ",
    "com.alibaba.dingtalkmac": "钉钉",
    "com.electron.lark": "飞书",
    "com.bytedance.feishu": "飞书",
    "com.microsoft.outlook": "Outlook",
    "com.microsoft.teams": "Teams",
    "com.microsoft.teams2": "Teams",
    "com.citrolabs.ego.lite": "Ego Browser",
    "com.apple.safari": "Safari",
    "com.google.chrome": "Chrome",
    "org.mozilla.firefox": "Firefox",
    "com.anthropic.claude": "Claude",
}


def friendly_app_name(bundle_id):
    bid = (bundle_id or "").strip()
    if not bid:
        return "系统"
    low = bid.lower()
    if low in FRIENDLY_APP_NAMES:
        return FRIENDLY_APP_NAMES[low]
    last = bid.split(".")[-1]
    return last.replace("-", " ").replace("_", " ").capitalize() or bid


def classify_notice_category(bundle_id):
    low = (bundle_id or "").lower()
    if any(k in low for k in ("antigravity", "claude", "codex", "cursor", "zed", "copilot", "windsurf")):
        return "agent"
    if any(k in low for k in ("mail", "outlook", "spark", "mimestream", "airmail", "thunderbird")):
        return "mail"
    return "app"


def cmd_notices():
    now_ts = int(time.time())
    items = []
    source = "macOS"
    try:
        user_dir = subprocess.check_output(["getconf", "DARWIN_USER_DIR"], stderr=subprocess.DEVNULL, timeout=1.5).decode("utf-8", "ignore").strip()
        db_path = os.path.join(user_dir, "com.apple.notificationcenter", "db2", "db")
        if not os.path.exists(db_path):
            print(json.dumps({"updatedAt": now_ts, "source": "unavailable", "items": []}, ensure_ascii=False))
            return

        con = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=1.5)
        try:
            rows = con.execute(
                """
                SELECT r.rec_id, a.identifier, r.delivered_date, r.data
                FROM record r
                LEFT JOIN app a ON r.app_id = a.app_id
                ORDER BY r.delivered_date DESC
                LIMIT 45
                """
            ).fetchall()
        finally:
            con.close()

        code_re = re.compile(r"(?:验证码|校验码|动态码|code|OTP)[^\dA-Za-z]{0,8}(\d{4,8})", re.I)
        time_re = re.compile(r"(?:今天|明天|后天|周[一二三四五六日天]|星期[一二三四五六日天]|\d{1,2}月\d{1,2}日)[^，。\n]{0,12}?\d{1,2}[:：点时]\d{0,2}")

        for rec_id, bundle_id, delivered_date, blob in rows:
            if not blob:
                continue
            bid = str(bundle_id or "").strip()
            try:
                pl = plistlib.loads(blob)
            except Exception:
                continue
            if not isinstance(pl, dict):
                continue
            req = pl.get("req")
            if not isinstance(req, dict):
                continue
            raw_title = req.get("titl")
            raw_sub = req.get("subt")
            raw_body = req.get("body")
            title = raw_title.strip() if isinstance(raw_title, str) else ""
            subtitle = raw_sub.strip() if isinstance(raw_sub, str) and raw_sub.strip() else None
            body = raw_body.strip() if isinstance(raw_body, str) else ""

            if bid.startswith("com.apple.controlcenter.notifications.focus") and (not body or body.startswith("[")):
                continue
            if not title and not body:
                continue

            ts = now_ts
            if delivered_date is not None:
                try:
                    cocoa = float(delivered_date)
                    cand = int(round(cocoa + 978307200))
                    if 1500000000 <= cand <= now_ts + 86400:
                        ts = cand
                except Exception:
                    pass

            full_text = f"{title} {body}"
            cm = code_re.search(full_text)
            verify_code = cm.group(1) if cm else None
            tm = time_re.search(full_text)
            suggested = tm.group(0).strip() if tm else None

            items.append({
                "id": f"nc-{rec_id}",
                "bundleId": bid,
                "appName": friendly_app_name(bid),
                "title": title or friendly_app_name(bid),
                "subtitle": subtitle,
                "body": body.replace("\xa0", " ")[:400],
                "timestamp": ts,
                "category": classify_notice_category(bid),
                "verifyCode": verify_code,
                "suggestedEventTime": suggested,
                "source": "macOS",
            })
    except Exception:
        source = "unavailable"

    print(json.dumps({
        "updatedAt": now_ts,
        "source": source,
        "items": items,
    }, ensure_ascii=False))


def main():
    args = sys.argv[1:]
    if not args or args[0] in ("antigravity", "ai"):
        force_price = "--refresh-prices" in args
        cmd_antigravity(force_price=force_price)
    elif args[0] == "music":
        cmd_music()
    elif args[0] == "music-cmd" and len(args) >= 2:
        cmd_music_ctrl(args[1])
    elif args[0] == "weather":
        city = " ".join(args[1:]) if len(args) >= 2 else "Beijing"
        cmd_weather(city)
    elif args[0] == "devices":
        cmd_devices()
    elif args[0] == "notices":
        cmd_notices()
    else:
        print(json.dumps({"error": f"unknown subcommand: {args[0]}"}))
        sys.exit(1)


if __name__ == "__main__":
    main()
