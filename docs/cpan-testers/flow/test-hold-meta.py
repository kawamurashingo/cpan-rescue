"""Non-root fixtures, local directories only."""
from pathlib import Path
from hashlib import sha256
import os, re, subprocess, tempfile
assert os.getuid() != 0
src=Path(__file__).with_name('hold-meta.pl').read_text()
def data(dist):
    return f"Subject: PASS {dist} amd64-freebsd-thread-multi 15.1-release-p6\nReport: fixture\n".encode()
with tempfile.TemporaryDirectory() as tmp:
    root=Path(tmp)
    mark=root/('.relay-attempt-'+sha256(b'meta-0.015').hexdigest())
    for path in [mark, root/'sent',root/'incoming',root/'inflight']:
        path.mkdir(mode=0o700)
    script=src.replace('/home/cpansend',tmp)
    script=re.sub(r'my \(\$u,\$g\).*?chdir \$home', 'chdir $home',script,flags=re.S)
    for var,dist in [('target','meta-0.015'),('control','meta-0.016')]:
        script=re.sub(r'my \$'+var+r'="[a-f0-9]{64}";','my $'+var+'="'+sha256(data(dist)).hexdigest()+'";',script)
    tool=root/'test.pl'
    tool.write_text(script)
    for i in range(37):
        (root/'sent'/f'{i}.rpt').write_bytes(data(f'x-{i}' if i else 'meta-0.016'))
    f=root/'inflight'/'pass.meta-0.015.amd64-freebsd-thread-multi.15.1-release-p6.123.45.rpt'
    def run(mode,success):
        p=subprocess.run(['perl',tool,mode],capture_output=True,text=True)
        assert (p.returncode==0)==success,(p.stdout,p.stderr)
        print(p.stdout.strip(),p.stderr.strip())
    f.write_bytes(data('meta-0.015')+b'x')
    run('--isolate',False)
    f.write_bytes(data('meta-0.015'))
    extra=root/'incoming'/'extra.rpt'
    extra.touch()
    run('--isolate',False)
    extra.unlink()
    mark.rmdir()
    run('--isolate',False)
    mark.mkdir(mode=0o700)
    run('--check',True)
    assert f.exists() and not list(mark.iterdir())
    run('--isolate',True)
    run('--isolate',False)
    assert not f.exists() and (mark/'uncertain.rpt').read_bytes()==data('meta-0.015')
    assert len(list((root/'sent').iterdir()))==37
