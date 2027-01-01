"""Isolated Linux fixtures. Substitute paths and IDs, no network or queue sender."""
import hashlib
import os
from pathlib import Path
import re
import subprocess
import tempfile
import relay

here = Path(__file__).resolve().parent
source=(here/"guest.pl").read_text()
assert os.getuid()!=0, "use an unprivileged test user"
with tempfile.TemporaryDirectory() as tmp:
    os.chdir(tmp)
    for d in "reports reports/hold export drop sent incoming inflight".split():
        Path(d).mkdir(mode=0o700)
    script=source.replace('/home/cpansmoke/reports',tmp+'/reports').replace('/home/cpansend',tmp).replace('/var/cpan-sftp',tmp)
    script=script.replace('/usr/local/libexec/cpan-relay.pl','guest.pl')
    script=re.sub(r'sub become \{.*?\n\}', 'sub become {}',script,flags=re.S)
    script=script.replace('getgrnam("cpanpull")','$)').replace('my $gid=$);','my $gid=1;').replace('chown(0,$group,$tmp)==1','1')
    script=script.replace("/etc/cpan-relay.approved",tmp+"/approved").replace("$st[4]==0","$st[4]==$>").replace('system("/usr/local/bin/perl",$send)','system("/usr/bin/perl",$send)')
    Path("guest.pl").write_text(script)
    def guest(mode,fail=False):
        p=subprocess.run(["perl","guest.pl",mode],text=True,capture_output=True)
        print(mode,p.stdout.strip(),p.stderr.strip())
        assert bool(p.returncode)==fail
        return p.stdout+p.stderr
    def report(dist,number,folder="reports"):
        filename=f"pass.{dist}.amd64-freebsd-thread-multi.15.1-release-p6.{number}.42.rpt"
        f=Path(folder)/filename
        f.write_text(f"From: tester\nX-Test-Reporter-Perl: 5.42.3\nSubject: PASS {dist} amd64-freebsd-thread-multi 15.1-release-p6\nReport: test\n")
        os.utime(f,(1000000,1000000))
        return f
    name="Dist-Zilla-Plugin-Clean-0.07"
    report(name,1,"sent")
    report(name,2)
    report("Never-1",1,"reports/hold")
    for i in range(7):
        report(f"Example-{i}",1)
    report("Example-3",2)
    report("File-Marker-0.14",1)
    report("Bad-1",1).write_text("bad")
    report("Large-1",1).write_bytes(b"x"*262145)
    (Path("reports")/"pass.Link.rpt").symlink_to("/dev/null")
    Path("reports/fail.Test.rpt").touch()
    assert "status=EMPTY pending=0" in guest("audit")
    def audit_sample():
        raw=b"X-Test-Reporter-Perl: 5.42.3\nSubject: PASS Private-1 amd64-freebsd-thread-multi 15.1-release-p6\nReport: test\npassword=fixture-value\nuser@example.test\n/home/test/\n"
        sha=hashlib.sha256(raw).hexdigest()
        key=hashlib.sha256(b"private-1").hexdigest()
        f=Path("drop")/(key+"-"+sha+".ready")
        f.write_bytes(raw)
        out=guest("audit")
        assert "status=MANUAL_REVIEW pending=1" in out and "secret=1 email=1 home=1 ip=0 submitted=0" in out
        assert all(x not in out for x in ("fixture-value","example.test","Private-1",key,sha))
        assert f.read_bytes()==raw and not list(Path("incoming").iterdir())
        f.write_bytes(b"changed")
        guest("audit",True)
        f.unlink()
    audit_sample()
    assert "unique=8" in guest("inventory")
    guest("history")
    guest("catalog")
    guest("ledger")
    # Exercise local OpenSSH in direct mode; only replace the absolute chroot paths.
    relay.client=lambda vm:["sftp","-D","/usr/lib/openssh/sftp-server"+(" -R" if vm==152 else ""),"-b","-"]
    real_run=subprocess.run
    def local_run(cmd,**kw):
        if cmd[0]=="sftp":
            kw["input"]=kw["input"].replace(" /export/"," export/").replace(" /drop"," drop")
        return real_run(cmd,**kw)
    relay.subprocess.run=local_run
    relay.relay(False)
    assert not list(Path("export").glob("*.blob"))
    for _ in range(3):
        guest("publish")
        relay.relay(True, bounded=True)
    assert len(list(Path("drop").glob("*.ready")))==5
    partial=Path("drop/.part-probe")
    partial.touch()
    guest("audit",True)
    try:
        relay.relay(True, bounded=True)
        raise AssertionError("ignored partial upload")
    except RuntimeError as e:
        assert "unfinished upload" in str(e)
    partial.unlink()
    relay.relay(True)
    files=list(Path("drop").glob("*.ready"))
    assert len(files)==7
    guest("audit",True)
    assert "new=7" in guest("review")
    report("Example-0",1,"sent")
    assert "new=6 duplicate=1" in guest("review")
    guest("dispatch",True)
    sender=Path("send-batch.pl")
    sender.write_text('my ($f)=glob("incoming/*.rpt"); $f=~s!^incoming/!!; rename "incoming/$f","sent/$f" or die;'.ljust(1496))
    sender.chmod(0o700)
    picks=[f for f in files if b"Example-0 " not in f.read_bytes()]
    script=script.replace('$dir[4]==0','$dir[4]==$>').replace('$out[4]==0','$out[4]==$>')
    Path("guest.pl").write_text(script)
    original=sender.read_bytes()
    pilot_files=picks[:5]
    held=[(f,f.read_bytes()) for f in files if f not in pilot_files and f in picks]
    for f,_ in held: f.unlink()
    targets=[hashlib.sha256(f.read_bytes()).hexdigest() for f in pilot_files]
    manifest=hashlib.sha256("".join(s+"\n" for s in sorted(targets)).encode()).hexdigest()
    def pilot(pin,ok=False):
        a=Path("approved.once")
        a.write_text("\n".join([pin]+targets)+"\n")
        a.chmod(0o600)
        p=subprocess.run(["perl","guest.pl","pilot",manifest],text=True,capture_output=True)
        print(p.stdout,p.stderr)
        assert (p.returncode==0)==ok
    assert len(list(Path("drop").glob("*.ready")))==6
    assert "status=MANUAL_REVIEW pending=5" in guest("audit")
    assert "exact_archive=1 pending=5 different_or_ambiguous=0" in guest("reconcile")
    guard=Path(".relay-attempt-"+pilot_files[0].name.split("-")[0])
    guest("triage",True)
    guard.mkdir(mode=0o700)
    guest("triage",True)
    uncertain=guard/"uncertain.rpt"
    uncertain.write_bytes(pilot_files[0].read_bytes())
    fixture=script.replace('sha256_hex("meta-0.015")','"'+guard.name.split("-")[-1]+'"').replace("c7a903a2bbd8d2b3e923dd5bad4d5fea1ca521c1c24f0dc7cc4802e4bc266475",targets[0])
    Path("guest.pl").write_text(fixture)
    assert "isolated=1 unattempted=4" in guest("triage")
    fresh=hashlib.sha256("".join(s+"\n" for s in sorted(targets[1:])).encode()).hexdigest()
    def preview_auto(ok):
        with open("auto","wb") as out:
            os.chmod("auto",0o600)
            result=subprocess.run(["perl","guest.pl","preview-new"],stdout=out,stderr=subprocess.PIPE)
        assert (result.returncode==0)==ok,result.stderr
        if ok:
            assert ("manifest="+fresh).encode() in result.stderr
            assert targets[0].encode() not in result.stderr and result.stderr.count(b"candidate ")==4
            assert Path("auto").read_bytes().count(b"=== Example-")==4
            assert not Path("approved.once").exists()
        else:
            assert not Path("auto").read_bytes() and b"candidate " not in result.stderr
    preview_auto(True)
    assert subprocess.run(["perl","guest.pl","preview-new"],capture_output=True).returncode
    def preview_fresh(mode,digest,ok):
        with open("fresh","wb") as out:
            os.chmod("fresh",0o600)
            result=subprocess.run(["perl","guest.pl",mode,digest],stdout=out,stderr=subprocess.PIPE)
        assert (result.returncode==0)==ok, result.stderr
        content=Path("fresh").read_bytes()
        if ok:
            assert content.count(b"Example-")==4 and pilot_files[0].read_bytes().split(b"PASS ")[1].split()[0] not in content
        else:
            assert not content
    for mode in ("classify-new","focus-new"):
        preview_fresh(mode,fresh,True)
        preview_fresh(mode,manifest,False)
    once=Path("approved.once")
    def fresh_pilot(mode,digest,ok):
        r=subprocess.run(["perl","guest.pl",mode,digest],capture_output=True,text=True)
        assert (r.returncode==0)==ok,(r.stdout,r.stderr)
        return r.stdout
    def approve_four(pin):
        once.write_text("\n".join([pin]+targets[1:])+"\n")
        once.chmod(0o600)
    approve_four("0"*64)
    fresh_pilot("pilot-new",fresh,False)
    approve_four(hashlib.sha256(original).hexdigest())
    fresh_pilot("pilot-new",manifest,False)
    assert "CHECK PASS isolated=1 approved=4 submitted=0" in fresh_pilot("check-new",fresh,True)
    assert once.exists() and len(list(Path("sent").iterdir()))==2
    assert "Verified 4/4" in fresh_pilot("pilot-new",fresh,True)
    preview_auto(False)
    assert not once.exists() and len(list(Path("sent").iterdir()))==6
    assert uncertain.read_bytes()==pilot_files[0].read_bytes()
    approve_four(hashlib.sha256(original).hexdigest())
    fresh_pilot("pilot-new",fresh,False)
    once.unlink()
    for f in Path("sent").glob("*.rpt"):
        if hashlib.sha256(f.read_bytes()).hexdigest() in targets[1:]: f.unlink()
    for f in Path(".").glob(".relay-attempt-*"):
        if f!=guard: f.rmdir()
    uncertain.write_bytes(uncertain.read_bytes()+b"change")
    preview_auto(False)
    preview_fresh("focus-new",fresh,False)
    guest("triage",True)
    uncertain.unlink()
    guard.rmdir()
    Path("guest.pl").write_text(script)
    archived=next(Path("sent").glob("pass.Example-0.*"))
    saved=archived.read_bytes()
    archived.write_bytes(saved+b"changed")
    assert "different_or_ambiguous=1" in guest("reconcile",True)
    archived.write_bytes(saved)
    for mode in ["classify","focus"]:
        with open("preview","wb") as out:
            os.chmod("preview",0o600)
            p=subprocess.run(["perl","guest.pl",mode,manifest],stdout=out)
        assert p.returncode==0 and b"Example-0 " not in Path("preview").read_bytes()
    pilot("0"*64)
    assert len(list(Path("sent").iterdir()))==2
    sender.write_text(('if (-f "first") {exit 7} open my $h,">first" or die; close $h; '+original.decode().strip()).ljust(1496))
    pilot(hashlib.sha256(sender.read_bytes()).hexdigest())
    assert len(list(Path("sent").iterdir()))==3 and len(list(Path("incoming").iterdir()))==1
    for f in Path("incoming").iterdir(): f.unlink()
    for f in Path("sent").glob("*.rpt"):
        if hashlib.sha256(f.read_bytes()).hexdigest() in targets: f.unlink()
    for f in Path(".").glob(".relay-attempt-*"): f.rmdir()
    sender.write_bytes(original)
    pilot(hashlib.sha256(sender.read_bytes()).hexdigest(),True)
    assert len(list(Path("sent").iterdir()))==7 and not Path("approved.once").exists()
    assert "exact_archive=6 pending=0 different_or_ambiguous=0" in guest("reconcile")
    assert len(list(Path("drop").glob("*.ready")))==6
    pilot(hashlib.sha256(sender.read_bytes()).hexdigest())
    assert len(list(Path("sent").iterdir()))==7
    for f in Path("sent").glob("*.rpt"):
        if hashlib.sha256(f.read_bytes()).hexdigest() in targets: f.unlink()
    for f in Path(".").glob(".relay-attempt-*"): f.rmdir()
    for f,data in held: f.write_bytes(data)
    approval=Path("approved")
    approval.write_text(hashlib.sha256(picks[0].read_bytes()).hexdigest()+"\n")
    approval.chmod(0o600)
    assert "Local sent copy verified" in guest("dispatch")
    assert "No new approved" in guest("dispatch")
    approval.write_text(hashlib.sha256(picks[1].read_bytes()).hexdigest()+"\n")
    sender.write_text("exit 7;".ljust(1496))
    guest("dispatch",True)
    guest("dispatch",True)
    assert len(list(Path("incoming").iterdir()))==1
    for staged in Path("incoming").iterdir(): staged.unlink()
    guest("dispatch",True)
    files[0].write_bytes(b"bad")
    guest("review",True)
    Path("inflight/pending").touch()
    guest("ledger",True)
    guest("reconcile",True)
    guest("audit",True)
    for i in range(20):
        report(f"Later-{i}",1)
    def blobs():
        return list(Path("export").glob("*.blob"))
    before=len(blobs())
    assert before==8
    assert "max_add=5" in guest("export-check") and len(blobs())==before
    assert "added=5" in guest("publish-limited")
    assert "added=2" in guest("publish-limited")
    assert "added=0" in guest("publish-limited") and len(blobs())==15
    catalog=Path("export/catalog.v1")
    original=catalog.read_bytes()
    expected=hashlib.sha256("".join(sorted(f.stem+"\n" for f in blobs())).encode()).hexdigest()
    assert f"matched=15 manifest={expected}" in guest("export-proof")
    assert catalog.read_bytes()==original and len(blobs())==15
    catalog.write_bytes(original.replace(b" 1\n",b" 0\n",1))
    guest("export-proof",True)
    catalog.write_bytes(original)
    item=next(f for f in Path("reports").glob("*.rpt") if f.read_bytes()==blobs()[0].read_bytes())
    held=item.rename(Path("reports/hold")/item.name)
    guest("export-proof",True)
    held.rename(item)
    stale=Path("export/.pending-interrupted")
    stale.touch()
    guest("publish-limited",True)
    stale.unlink()
    def retire(mode, digest=expected, fail=False):
        p=subprocess.run(["perl","guest.pl",mode,digest],text=True,capture_output=True)
        assert bool(p.returncode)==fail, (p.stdout,p.stderr)
        return p.stdout+p.stderr
    files={f.name:f.read_bytes() for f in blobs()}
    sources={f.name:f.read_bytes() for f in Path("reports").glob("*.rpt")}
    archive=Path("export")/(".retired-"+expected)
    retire("retire", "0"*64, True)
    assert "to_move=15 already_moved=0" in retire("retire-check")
    assert not archive.exists() and len(blobs())==15 and catalog.read_bytes()==original
    archive.mkdir(mode=0o700)
    for f in blobs()[:3]:
        f.rename(archive/f.name)
    guest("publish-limited",True)
    assert "to_move=12 already_moved=3" in retire("retire-check")
    assert "archived=15 active=0" in retire("retire")
    retire("retire",fail=True)
    assert not blobs() and b" 1\n" not in catalog.read_bytes()
    assert {f.name:f.read_bytes() for f in archive.iterdir()}==files
    assert {f.name:f.read_bytes() for f in Path("reports").glob("*.rpt")}==sources
    # Different bytes with a retired key must still be excluded.
    old=next(f for f in Path("reports").glob("*.rpt") if f.read_bytes() in files.values())
    old.write_bytes(old.read_bytes()+b"changed\n")
    os.utime(old,(1000000,1000000))
    changed=hashlib.sha256(old.read_bytes()).hexdigest()
    assert "added=5" in guest("publish-limited")
    assert len(blobs())==5
    guest("publish-limited")
    guest("publish-limited")
    assert not any(f.name in files or f.stem==changed for f in blobs())
    assert "excluded_keys=15" in guest("export-check")
    archive.chmod(0o755)
    guest("publish-limited",True)
    archive.chmod(0o700)
    assert "matched=" in guest("export-proof")
    # A second export window contains twelve public copies, a hold and two others.
    for i in range(6):
        report(f"Window-{i}",1)
    guest("publish-limited")
    active=sorted(blobs())
    assert len(active)==15
    kept={f:f.read_bytes() for f in active[12:]}
    def label(f):
        return f.read_bytes().split(b"Subject: PASS ")[1].split()[0].decode()
    def digest_set(items):
        return hashlib.sha256("".join(sorted(f.stem+"\n" for f in items)).encode()).hexdigest()
    subset=digest_set(active[:12])
    priv=Path('export')/('.retired-12-'+subset)
    case=script.replace('sha256_hex("meta-0.015")','sha256_hex(lc "'+label(active[12])+'")')
    case=case.replace('c7a903a2bbd8d2b3e923dd5bad4d5fea1ca521c1c24f0dc7cc4802e4bc266475',active[12].stem)
    case=re.sub(r'(?s)(my %public=.*?qw\().*?\);',r'\g<1>'+" ".join(map(label,active[:12]))+');',case)
    Path("guest.pl").write_text(case)
    before=catalog.read_bytes()
    retire("retire",digest_set(active),True)
    retire("retire-public","0"*64,True)
    assert "selected=12 protected=1 remaining=3" in retire("retire-public-check",subset)
    assert not priv.exists() and catalog.read_bytes()==before
    priv.mkdir(mode=0o700)
    for f in active[:2]:
        f.rename(priv/f.name)
    guest("publish-limited",True)
    assert "to_move=10 already_moved=2" in retire("retire-public-check",subset)
    assert "archived=12 active=3" in retire("retire-public",subset)
    assert "matched=3" in guest("export-proof")
    assert all(f.read_bytes()==data for f,data in kept.items())
    assert "excluded_keys=27" in guest("publish-limited")
    assert all(f.read_bytes()==data for f,data in kept.items())
    assert all(not f.exists() for f in active[:12])
    retire("retire-public",subset,True)
    Path("guest.pl").write_text(script)
    blobs()[0].write_bytes(b"corrupt")
    guest("publish-limited",True)
    print("fixture tests passed")
