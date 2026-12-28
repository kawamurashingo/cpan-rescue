"""Exercise GET-only fourth through seventh batch lookup without network access."""
import contextlib
import io
import json
import uuid
from unittest.mock import patch
import check

class Reply(io.BytesIO):
    status = 200

def row(dist, version, when="10:47"):
    return dict(dist=dist, version=version, grade="pass", perl="5.42.3",
                platform="amd64-freebsd-thread-multi", osvers="15.1-release-p6",
                date=f"2026-12-28T{when}:00Z", guid=str(uuid.uuid4()), reporter="private")

control = row("meta", "0.016", "01:44")
control["guid"] = "3e8bdea6-0260-11f2-9892-f62d14216ee6"
check.BATCHES["custom"] = check.custom_batch(["1798457867"] + [f"{d}={v}" for d,v in check.SEVENTH])
assert check.BATCHES["custom"] == check.BATCHES["seventh"]
for bad in (["invalid","mb=1"],["1798457867","../x=2"],["1798457867","x=1","X=1"],["1798457867","meta=0.015"]):
    try:
        check.custom_batch(bad)
    except ValueError:
        continue
    raise AssertionError(bad)
for batch, targets, when in [("fourth",check.RESUMED.items(),"10:47"),("fifth",check.FIFTH.items(),"10:57"),("sixth",check.SIXTH,"11:17"),("seventh",check.SEVENTH,"11:37"),("custom",check.SEVENTH,"11:38")]:
    recent = [row(k.lower(), v, when) for k,v in targets]
    recent += [row("mb", "0.67", "10:46"), row("mb", "0.68"), row("other","0.67"), row("libwww-perl","6.83","10:56"), row("match-simple","0.01","10:58")]
    recent += [row("libnet","3.19","11:15"), row("libnet","3.20","11:17")]
    recent += [row("libintl-perl","1.38","11:38"), row("lib-relative","1.002","11:36")] if batch in ("seventh","custom") else []
    for individual in (False, True):
        for delayed in (False, True):
            def mock(url, timeout):
                assert url.startswith("https://api.cpantesters.org/v3/summary")
                if "/meta/0.016?" in url:
                    rows = [control]
                elif "/meta/0.015?" in url:
                    rows = [row("meta", "0.015", "03:10")] if delayed else []
                elif individual:
                    rows = [r for r in recent if "/"+r["dist"]+"/"+r["version"]+"?" in url.lower()]
                else:
                    rows = recent
                return Reply(json.dumps(rows).encode())
            with patch("urllib.request.urlopen", mock), patch("time.sleep"), contextlib.redirect_stdout(io.StringIO()) as out:
                check.main(individual=individual, meta=True, follow=True, batch=batch)
            result = out.getvalue()
            assert result.count("same_reporter=YES") == len(targets)+1+delayed, result
            assert ("meta-0.015 UNCONFIRMED" in result) == (not delayed)
            if batch=="sixth":
                for d,v in targets:
                    assert result.count(f"{d}-{v} 2026-12-28")==1,result
            assert "private" not in result and "Reference GUID: OK" in result
print("Fourth through seventh batch fixtures passed")
