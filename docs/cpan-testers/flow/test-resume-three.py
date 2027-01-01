from pathlib import Path
import os,re,tempfile,subprocess,hashlib
assert os.getuid()!=0
src=Path(__file__).with_name("resume-three.pl").read_text()
def sha(b):return hashlib.sha256(b).hexdigest()
def data(n):return f"X-Test-Reporter-Perl: 5.42.3\nSubject: PASS {n} amd64-freebsd-thread-multi 15.1-release-p6\nReport: fixture\n".encode()
with tempfile.TemporaryDirectory() as tmp:
    base=Path(tmp)
    for d in ['incoming','inflight','sent','drop']: (base/d).mkdir(mode=0o700)
    names=['meta-0.016','meta-0.015','match-simple-XS-0.002','multidimensional-0.014','mb-0.67']
    ids=[sha(data(n)) for n in names]
    manifest=sha(''.join(v+'\n' for v in sorted(ids)).encode())
    def guard(n):return base/('.relay-attempt-'+sha(n.lower().encode()))
    guard(names[1]).mkdir(mode=0o700)
    held=guard(names[1])/'uncertain.rpt'
    for i,n in enumerate(names):
        (base/'drop'/(sha(n.lower().encode())+'-'+ids[i]+'.ready')).write_bytes(data(n))
    for i,n in enumerate([names[0],'Dist-Zilla-Plugin-Clean-0.07']+[f'X-{j}' for j in range(35)]):
        (base/'sent'/f'{i}.rpt').write_bytes(data(n))
    sender=base/'send-batch.pl'
    sender.write_text('my ($f)=glob("incoming/*.rpt"); $f=~s!^incoming/!!; rename "incoming/$f","sent/$f" or die;'.ljust(1496))
    sender.chmod(0o700)
    s=src.replace('/home/cpansend',tmp).replace('/var/cpan-sftp',tmp).replace('/usr/local/bin/perl','/usr/bin/perl')
    s=re.sub(r'sub become \{.*?\n\}','sub become {}',s,flags=re.S)
    vals=iter([sha(sender.read_bytes()),ids[1],ids[0],*ids[2:],manifest])
    s=re.sub('[0-9a-f]{64}',lambda m:next(vals),s)
    script=base/'test.pl'
    script.write_text(s)
    def run(mode,ok):
        p=subprocess.run(['perl',script,mode],capture_output=True,text=True)
        print(p.stdout,p.stderr)
        assert (p.returncode==0)==ok
    run('--send-three',False)
    held.write_bytes(data(names[1]))
    guard(names[-1]).mkdir()
    run('--send-three',False)
    guard(names[-1]).rmdir()
    run('--check',True)
    assert len(list((base/'sent').iterdir()))==37
    run('--send-three',True)
    run('--send-three',False)
    done=[f.read_bytes() for f in (base/'sent').iterdir()]
    assert len(done)==40 and all(done.count(data(n))==1 for n in names[2:])
    assert held.read_bytes()==data(names[1]) and held.read_bytes() not in done
