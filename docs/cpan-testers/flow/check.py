#!/usr/bin/env python3
"""Read-only CPAN Testers lookup for the 2026-12-27 VM 151 pilot (Linux)."""
import codecs
import json
import re
import signal
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

TARGETS = dict(zip(
    ("utf8-all", "true", "syntax", "subroutines", "strictures"),
    ("0.027", "v1.0.2", "0.004", "0.001", "2.000006")))
SECOND = {"perl-ldap": "0.68", "podlators": "v6.1.1", "smallnum": "1.02",
          "prefork": "1.05", "podlinkcheck": "15"}
ANCHOR = "f75fd82a-0197-11f2-9d90-c937b3200ca6"
URL = "https://api.cpantesters.org/v3/summary?" + urllib.parse.urlencode(
    dict(osname="freebsd", perl="5.42.3", grade="pass", since="2026-12-27T01:45:00Z"))
LIMIT = 8 * 1024 * 1024


def records(response, stats):
    """Yield complete array elements without waiting for the final HTTP chunk."""
    decoder = json.JSONDecoder()
    utf = codecs.getincrementaldecoder("utf-8-sig")()
    buf, state = "", "start"
    while True:
        chunk = response.read1(16384)
        stats["bytes"] += len(chunk)
        if stats["bytes"] > LIMIT:
            raise ValueError("size limit")
        buf += utf.decode(chunk, final=not chunk)
        while buf.strip():
            buf = buf.lstrip()
            if state == "start":
                if not buf.startswith("["):
                    raise ValueError("expected array")
                state, buf = "first", buf[1:]
            elif state in ("first", "comma") and buf.startswith("]"):
                return
            elif state == "comma":
                if not buf.startswith(","):
                    raise ValueError("expected separator")
                state, buf = "item", buf[1:]
            else:
                try:
                    row, end = decoder.raw_decode(buf)
                except json.JSONDecodeError:
                    break
                if not isinstance(row, dict):
                    raise ValueError("expected object")
                buf, state = buf[end:], "comma"
                stats["rows"] += 1
                yield row
        if not chunk or len(buf) > 262144:
            raise ValueError("partial or oversized object")


def candidate(row, second=False):
    dist = row.get("dist")
    anchor = str(row.get("guid")).lower() == ANCHOR
    if second and not anchor:
        targets = SECOND
        window = r"2026-12-27T(?:0[3-9]|1[0-5]):[0-5][0-9]:[0-5][0-9]Z"
    else:
        targets = {"true": TARGETS["true"]} if anchor else TARGETS
        window = r"2026-12-27T0(?:1:(?:4[5-9]|5[0-9])|2:0[0-5]):[0-5][0-9]Z"
    return (isinstance(dist, str) and dist in targets and row.get("version") == targets[dist]
            and str(row.get("grade")).lower() == "pass" and row.get("perl") == "5.42.3"
            and row.get("platform") == "amd64-freebsd-thread-multi"
            and row.get("osvers") == "15.1-release-p6"
            and re.fullmatch(window, str(row.get("date")))
            and re.fullmatch(r"[\da-fA-F]{8}(?:-[\da-fA-F]{4}){3}-[\da-fA-F]{12}", str(row.get("guid")), re.ASCII))


def requests(second, individual):
    if not second:
        yield "first", URL
        return
    base = "https://api.cpantesters.org/v3/summary"
    query = urllib.parse.urlencode(dict(osname="freebsd", perl="5.42.3",
                                       grade="pass", since="2026-12-27T03:00:00Z"))
    if individual:
        for dist, version in SECOND.items():
            yield dist, f"{base}/{dist}/{version}?{query}"
    else:
        yield "second", base + "?" + query
    yield "anchor", base + "/true/v1.0.2?osname=freebsd"


def main(second=False, individual=False):
    selected = SECOND if second else TARGETS
    stats = dict(bytes=0, rows=0)
    found = {}
    started = time.monotonic()
    limit = 150 if individual else 60

    def tick(*_):
        elapsed = int(time.monotonic() - started + 0.5)
        if elapsed >= limit:
            raise TimeoutError()
        print(f"{elapsed}s  bytes={stats['bytes']}  rows={stats['rows']}  hits={len(found)}", flush=True)

    print(f"GET only | max {limit}s | no submission", flush=True)
    signal.signal(signal.SIGALRM, tick)
    signal.setitimer(signal.ITIMER_REAL, 5, 5)
    status = "complete"
    try:
        failures = 0
        for label, url in requests(second, individual):
            if label == "anchor" and (not found or ANCHOR in found):
                continue
            print("Query:", label, flush=True)
            try:
                with urllib.request.urlopen(url, timeout=25) as response:
                    print("HTTP", response.status, flush=True)
                    for row in records(response, stats):
                        if not candidate(row, second):
                            continue
                        key = row["guid"].lower()
                        if label == "anchor" and key != ANCHOR:
                            continue
                        found[key] = row
                        if label == "anchor":
                            break
                        if second and not individual and selected.keys() <= {r["dist"] for r in found.values()}:
                            break
                        if not second:
                            ref = found.get(ANCHOR, {}).get("reporter")
                            if ref and selected.keys() <= {r["dist"] for r in found.values() if r.get("reporter") == ref}:
                                break
                failures = 0
            except urllib.error.HTTPError as exc:
                failures += 1
                status = "partial"
                print(label, "HTTP", exc.code, flush=True)
                if exc.code == 429 or (exc.headers and exc.headers.get("Retry-After")):
                    break
            except (OSError, ValueError) as exc:
                failures += 1
                status = "partial"
                print(label, type(exc).__name__, flush=True)
            if failures >= 2:
                print("Two consecutive errors; stopping requests")
                break
            if time.monotonic() - started >= limit:
                raise TimeoutError()
            if individual and label != "anchor":
                time.sleep(2)
    except KeyboardInterrupt:
        status = "interrupted"
    except Exception as exc:
        status = "incomplete: " + type(exc).__name__
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
    print(status, "| rows:", stats["rows"])
    anchor = found.get(ANCHOR, {})
    ref = anchor.get("reporter") if anchor.get("dist") == "true" else None
    for dist in selected:
        matches = [(key, r) for key, r in found.items() if r["dist"] == dist]
        if not matches:
            print(dist, "UNCONFIRMED")
        for key, r in matches:
            who = r.get("reporter")
            same = ("YES" if ref == who else "NO") if ref and who else "UNKNOWN"
            print(dist, r["date"], "same_reporter=" + same, key)


if __name__ == "__main__":
    if sys.argv[1:] not in ([], ["--second"], ["--individual"]):
        sys.exit("usage: check.py [--second|--individual]")
    main(bool(sys.argv[1:]), "--individual" in sys.argv)
