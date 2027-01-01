#!/usr/bin/env python3
"""Read-only CPAN Testers lookup for the VM 151 pilots (Linux)."""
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
THIRD = {"namespace-sweep": "0.006", "perl-critic-policy-prohibitunusedimports": "1.003",
         "namespace-autoclean": "0.31", "namespace-allclean": "v0.41.0",
         "namespace-clean": "0.27"}
META = {"meta-0.015": "0.015", "meta-0.016": "0.016"}
RESUMED = {"match-simple-XS": "0.002", "multidimensional": "0.014", "mb": "0.67"}
FIFTH = {"libwww-perl": "6.83", "local-lib": "2.000029", "libxml-perl": "0.08",
         "match-simple": "0.012"}
SIXTH = (("libnet", "3.19"), ("libintl-perl", "1.38"),
         ("libnet", "3.18"), ("libnet", "3.17"))
SEVENTH = (("lib-relative", "1.002"), ("libintl-perl", "1.37"),
           ("lib-filter", "0.281"), ("lexical-underscore", "0.004"))
BATCHES = {
    "seventh": (SEVENTH, "2026-12-28T11:37:00Z", "2026-12-28T11:36:00Z"),
    "sixth": (SIXTH, "2026-12-28T11:16:00Z", "2026-12-28T11:15:00Z"),
    "fourth": (tuple(RESUMED.items()), "2026-12-28T10:47:00Z", "2026-12-28T10:46:00Z"),
    "fifth": (tuple(FIFTH.items()), "2026-12-28T10:57:00Z", "2026-12-28T10:56:00Z"),
}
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


def custom_batch(args):
    """Start at the UTC minute of the first archived filename timestamp."""
    if not 2 <= len(args) <= 6 or not re.fullmatch(r"[0-9]{10}", args[0]):
        raise ValueError("expected first Unix timestamp and 1-5 distribution=version pairs")
    start = int(args[0]) // 60 * 60
    targets, labels = [], set(META)
    for pair in args[1:]:
        parts = pair.split("=")
        if len(parts) != 2 or not all(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._+-]{0,149}", v) for v in parts):
            raise ValueError("invalid distribution=version")
        label = "-".join(parts).lower()
        if label in labels:
            raise ValueError("duplicate release or reserved meta control")
        labels.add(label)
        targets.append(tuple(parts))
    def utc(t):
        return time.strftime("%Y-%m-%dT%H:%M:00Z", time.gmtime(t))
    return tuple(targets), utc(start), utc(start-60)


def batch_label(batch, name, version):
    # Never collapse two versions of the same distribution into one hit.
    if batch and isinstance(name, str):
        for dist, ver in BATCHES[batch][0]:
            if name.lower() == dist.lower() and version == ver:
                return f"{dist}-{ver}"
    return None


def candidate(row, second=False, third=False, meta=False, follow=False, batch=None):
    dist = row.get("dist")
    anchor = str(row.get("guid")).lower() == ANCHOR
    if follow and anchor:
        return False
    if batch_label(batch, dist, row.get("version")):
        targets = {dist: row["version"]}
        window = r"20[0-9]{2}-[01][0-9]-[0-3][0-9]T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]Z"
        if str(row.get("date")) < BATCHES[batch][1]:
            return False
    elif meta and not anchor:
        if dist != "meta":
            return False
        dist = "meta-" + str(row.get("version"))
        targets = META
        window = r"2026-12-28T01:4[4-9]:[0-5][0-9]Z"
        if follow:
            window = r"20[0-9]{2}-[01][0-9]-[0-3][0-9]T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]Z"
            if str(row.get("date")) < "2026-12-28T01:44:00Z":
                return False
    elif third and not anchor:
        targets = THIRD
        window = r"2026-12-28T(?:00:5[7-9]|(?:0[1-9]|1[0-4]):[0-5][0-9]):[0-5][0-9]Z"
        if isinstance(dist, str):
            dist = dist.lower()
    elif second and not anchor:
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


def requests(second, individual, third=False, meta=False, follow=False, batch=None):
    if follow:
        if batch:
            base = "https://api.cpantesters.org/v3/summary"
            if individual:
                for name, version in BATCHES[batch][0]:
                    yield f"{name}-{version}", f"{base}/{name}/{version}?osname=freebsd"
            else:
                yield batch, base + "?" + urllib.parse.urlencode(dict(
                    osname="freebsd", perl="5.42.3", grade="pass", since=BATCHES[batch][2]))
        for name, version in META.items():
            yield name, f"https://api.cpantesters.org/v3/summary/meta/{version}?osname=freebsd"
        return
    if meta:
        base = "https://api.cpantesters.org/v3/summary"
        query = urllib.parse.urlencode(dict(osname="freebsd", perl="5.42.3",
                                           grade="pass", since="2026-12-28T01:43:00Z"))
        if individual:
            for name, version in META.items():
                yield name, f"{base}/meta/{version}?{query}"
        else:
            yield "meta", base + "?" + query
        yield "anchor", base + "/true/v1.0.2?osname=freebsd"
        return
    if not (second or third):
        yield "first", URL
        return
    base = "https://api.cpantesters.org/v3/summary"
    query = urllib.parse.urlencode(dict(osname="freebsd", perl="5.42.3",
                                       grade="pass", since="2026-12-28T00:57:00Z" if third else "2026-12-27T03:00:00Z"))
    if individual:
        for dist, version in (THIRD if third else SECOND).items():
            yield dist, f"{base}/{dist}/{version}?{query}"
    else:
        yield ("third" if third else "second"), base + "?" + query
    yield "anchor", base + "/true/v1.0.2?osname=freebsd"


def main(second=False, individual=False, third=False, meta=False, follow=False, batch=None):
    if follow:
        print("HOLD | public metadata only | no retry or queue changes")
    selected = META if meta else THIRD if third else SECOND if second else TARGETS
    if batch:
        selected = {**META, **{f"{d}-{v}": v for d, v in BATCHES[batch][0]}}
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
        for label, url in requests(second, individual, third, meta, follow, batch):
            if label == "anchor" and (not found or ANCHOR in found):
                continue
            print("Query:", label, flush=True)
            try:
                with urllib.request.urlopen(url, timeout=25) as response:
                    print("HTTP", response.status, flush=True)
                    for row in records(response, stats):
                        if not candidate(row, second, third, meta, follow, batch):
                            continue
                        key = row["guid"].lower()
                        if label == "anchor" and key != ANCHOR:
                            continue
                        if batch_label(batch, row["dist"], row["version"]):
                            name = batch_label(batch, row["dist"], row["version"])
                            row = dict(row, dist=name)
                        elif meta and key != ANCHOR:
                            row = dict(row, dist="meta-" + row["version"])
                        if third:
                            row = dict(row, dist=row["dist"].lower())
                        found[key] = row
                        if label == "anchor":
                            break
                        if (second or third) and not individual and selected.keys() <= {r["dist"] for r in found.values()}:
                            break
                        if not (second or third or meta):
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
            if (individual or batch) and label != "anchor":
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
    if follow:
        ref = None
        control = found.get("3e8bdea6-0260-11f2-9892-f62d14216ee6", {})
        if control.get("dist") == "meta-0.016" and control.get("date") == "2026-12-28T01:44:00Z":
            ref = control.get("reporter")
        print("Reference GUID:", "OK" if ref else "UNCONFIRMED")
    for dist in selected:
        matches = [(key, r) for key, r in found.items() if r["dist"] == dist]
        if not matches:
            print(dist, "UNCONFIRMED")
        for key, r in matches:
            who = r.get("reporter")
            same = ("YES" if ref == who else "NO") if ref and who else "UNKNOWN"
            print(dist, r["date"], "same_reporter=" + same, key)


if __name__ == "__main__":
    args = sys.argv[1:]
    if args[:1] == ["--batch"]:
        individual = args[-1] == "--individual"
        try:
            BATCHES["custom"] = custom_batch(args[1:-1] if individual else args[1:])
        except ValueError as exc:
            sys.exit(str(exc))
        sys.exit(main(individual=individual, meta=True, follow=True, batch="custom"))
    if args and args[0] in ("--fourth", "--fifth", "--sixth", "--seventh") and args[1:] in ([], ["--individual"]):
        sys.exit(main(individual="--individual" in args, meta=True, follow=True, batch=args[0][2:]))
    if args == ["--follow-meta"]:
        sys.exit(main(individual=True, meta=True, follow=True))
    if args not in ([], ["--second"], ["--individual"], ["--third"], ["--third", "--individual"],
                    ["--meta"], ["--meta", "--individual"]):
        sys.exit("usage: check.py [--fourth [--individual]|--fifth [--individual]|--sixth [--individual]|--seventh [--individual]|--batch EPOCH DIST=VERSION ... [--individual]|--follow-meta|--second|--individual|--third [--individual]|--meta [--individual]]")
    main(args in (["--second"], ["--individual"]), "--individual" in args, "--third" in args, "--meta" in args)
