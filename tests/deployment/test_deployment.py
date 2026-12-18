import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tarfile
import time
import unittest
import uuid

# These integration tests replace OS tools and use fixed production-shaped paths.
# Refuse execution anywhere except the dedicated disposable test container.
if not (os.environ.get('FLEETOPS_DEPLOY_TEST_CONTAINER') == '1' and Path('/.dockerenv').exists()
        and Path('/etc/fleetops-deployment-test-container').exists() and os.geteuid() == 0):
    raise RuntimeError('Deployment tests require the dedicated isolated Docker image')

APP = Path('/opt/fleetops-hardened')
STATE = Path('/var/lib/fleetops-deploy')
UPLOAD = Path('/var/tmp/fleetops-upload')
MOCK = Path('/tmp/fleetops-deploy-test')
SHA = 'a' * 40
HELPER = '/usr/local/sbin/fleetops-deploy'

MOCK_TOOL = r'''#!/usr/bin/python3
import json, os, sys, time
from pathlib import Path
root=Path('/tmp/fleetops-deploy-test'); path=root/'state.json'
s=json.loads(path.read_text()); args=sys.argv[1:]; tool=Path(sys.argv[0]).name
current=Path('/opt/fleetops-hardened/current').resolve().name
candidate=current.startswith('a'*40)
if tool=='systemctl':
    if args[0]=='show':
        p=args[args.index('-p')+1]
        print({'User':'fleetops','WorkingDirectory':'/opt/fleetops-hardened',
          'ExecStart':'{ path=/usr/bin/dotnet ; argv[]=/usr/bin/dotnet /opt/fleetops-hardened/current/FleetOps.Api.dll ; }' if s['mode']!='bad-unit' else 'old incompatible command',
          'ExecCondition':'','ExecStartPre':'','ExecStartPost':'','ExecStop':'','ExecStopPost':'','MainPID':str(s['pid'])}[p])
    elif args[0]=='stop':
        s['pid']=0; s['active']=False; path.write_text(json.dumps(s))
    elif args[0]=='restart':
        s['restarts'].append(current)
        path.write_text(json.dumps(s))
        if (s['mode']=='restart-fail' and candidate) or (s['mode']=='rollback-fail' and not candidate): sys.exit(1)
        s['counter']+=1; s['pid']=100 if (s['mode']=='pid-stale' and candidate) else s['counter']; s['active']=True
        path.write_text(json.dumps(s))
    elif args[0]=='is-active': sys.exit(0 if s['active'] else 3)
    elif args[0]!='reset-failed': sys.exit(90)
elif tool=='curl':
    url=args[-1]
    s['probes'].append(url); path.write_text(json.dumps(s))
    if s['mode']=='hold' and candidate: time.sleep(1)
    if s['mode']=='preflight-fail' or (candidate and s['mode'] in ('health-fail','rollback-fail')) or (candidate and s['mode']=='proxy-fail' and ':8080/' in url): sys.exit(22)
    print('200',end='')
elif tool=='sleep': time.sleep(0.01)
elif tool=='logger': pass
else: sys.exit(91)
'''

def application():
    return {
        'FleetOps.Api.dll': b'synthetic assembly, never executed',
        'FleetOps.Api.deps.json': json.dumps({'runtimeTarget': {'name': '.NETCoreApp,Version=v10.0/linux-x64'}}).encode(),
        'FleetOps.Api.runtimeconfig.json': json.dumps({'runtimeOptions': {'tfm': 'net10.0', 'frameworks': [{'name': 'Microsoft.NETCore.App'}, {'name': 'Microsoft.AspNetCore.App'}]}}).encode(),
        'appsettings.json': b'{"Logging":{"LogLevel":{"Default":"Information"}},"AllowedHosts":"*"}'
    }

class DeploymentTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        subprocess.run(['groupadd', '-f', 'fleetops'], check=True)
        subprocess.run(['useradd', '-r', '-g', 'fleetops', 'fleetops'], check=True)
        Path('/usr/local/lib/fleetops-deploy').mkdir(parents=True, exist_ok=True)
        shutil.copy('/source/verify_release.py', '/usr/local/lib/fleetops-deploy/verify_release.py')
        shutil.copy('/source/deploy-release.sh', HELPER)
        os.chmod(HELPER, 0o755)
        for tool in ('systemctl', 'curl', 'logger', 'sleep'):
            p=Path('/usr/bin')/tool
            p.write_text(MOCK_TOOL); p.chmod(0o755)

    def setUp(self):
        # All fixed paths are inside the verified disposable container, never host mounts.
        for path in (APP, STATE, UPLOAD, MOCK):
            if path.exists(): shutil.rmtree(path)
        APP.mkdir(mode=0o750); (APP/'releases').mkdir(mode=0o750)
        baseline=APP/'releases/baseline'; baseline.mkdir(mode=0o750)
        for name,data in application().items():
            (baseline/name).write_bytes(data); (baseline/name).chmod(0o640)
        (APP/'current').symlink_to(baseline)
        (APP/'appsettings.Production.json').write_text('production configuration sentinel')
        (APP/'keys').mkdir(mode=0o700); (APP/'keys/key-sentinel.xml').write_text('preserved encrypted-key sentinel')
        MOCK.mkdir(); self.set_mode('success')
        UPLOAD.mkdir(mode=0o1733); UPLOAD.chmod(0o1733)
        protected=[APP/'appsettings.Production.json', APP/'keys/key-sentinel.xml']
        for name in ('/etc/fleetops/config-sentinel','/etc/nginx/conf.d/fleetops-sentinel.conf', '/etc/systemd/system/fleetops.service', '/etc/rsyslog.d/fleetops-sentinel.conf', '/opt/aws/amazon-cloudwatch-agent/etc/fleetops-sentinel.json'):
            p=Path(name); p.parent.mkdir(parents=True, exist_ok=True); p.write_text('protected configuration sentinel'); p.chmod(0o640); protected.append(p)
        self.snapshot={str(p): (p.read_bytes(), stat.S_IMODE(p.stat().st_mode)) for p in protected}

    def set_mode(self, mode):
        (MOCK/'state.json').write_text(json.dumps({'mode':mode,'pid':100,'counter':100,'active':True,'restarts':[],'probes':[]}))

    def package(self, transform=None, manifest_change=None, symlink=False, upload_symlink=False, duplicate=False):
        nonce=uuid.uuid4().hex; directory=UPLOAD/nonce; directory.mkdir(mode=0o700)
        name=f'fleetops-api-linux-x64-{SHA}.tar.gz'; archive=directory/name
        files=application()
        if transform: transform(files)
        with tarfile.open(archive,'w:gz',format=tarfile.USTAR_FORMAT) as tar:
            for filename,data in files.items():
                entry=tarfile.TarInfo(filename); entry.size=len(data); entry.mode=0o640
                tar.addfile(entry,io.BytesIO(data))
            if symlink:
                entry=tarfile.TarInfo('escape'); entry.type=tarfile.SYMTYPE; entry.linkname='/etc'; tar.addfile(entry)
            if duplicate:
                entry=tarfile.TarInfo('FleetOps.Api.dll'); entry.size=1; tar.addfile(entry,io.BytesIO(b'x'))
        digest=hashlib.sha256(archive.read_bytes()).hexdigest()
        (directory/(name+'.sha256')).write_text(f'{digest}  {name}\n')
        manifest={'schemaVersion':1,'commitSha':SHA,'runId':'123','runAttempt':'1','archive':name,'sha256':digest,'runtimeIdentifier':'linux-x64','frameworkDependent':True,'sourceDirty':False}
        if manifest_change: manifest_change(manifest)
        (directory/'release-manifest.json').write_text(json.dumps(manifest))
        if upload_symlink:
            archive.rename(MOCK/'real.tar.gz'); archive.symlink_to(MOCK/'real.tar.gz')
        return [HELPER,'--upload-id',nonce,'--commit',SHA,'--run-id','123','--run-attempt','1','--sha256',digest]

    def run_deploy(self,args):
        result=subprocess.run(args,text=True,capture_output=True,timeout=30)
        for name,(data,mode) in self.snapshot.items():
            self.assertEqual(Path(name).read_bytes(),data); self.assertEqual(stat.S_IMODE(Path(name).stat().st_mode),mode)
        return result

    def assert_baseline(self): self.assertEqual((APP/'current').resolve().name,'baseline')

    def test_success_and_permissions(self):
        result=self.run_deploy(self.package()); self.assertEqual(result.returncode,0,result.stderr)
        target=(APP/'current').resolve(); self.assertEqual(target.name,f'{SHA}-123-1')
        self.assertEqual((APP/'previous').resolve().name,'baseline')
        receipt=STATE/f'{SHA}-123-1.previous'
        self.assertEqual(receipt.read_text().strip(),str(APP/'releases/baseline'))
        self.assertEqual(stat.S_IMODE(receipt.stat().st_mode),0o600)
        for p in [target,*target.rglob('*')]:
            self.assertEqual(p.stat().st_uid,0); self.assertEqual(stat.S_IMODE(p.stat().st_mode),0o750 if p.is_dir() else 0o640)
        probes=json.loads((MOCK/'state.json').read_text())['probes']
        for port in (5000,8080):
            for endpoint in ('live','ready'): self.assertIn(f'http://127.0.0.1:{port}/health/{endpoint}',probes)

    def test_restart_failure_rolls_back(self):
        self.set_mode('restart-fail'); result=self.run_deploy(self.package())
        self.assertNotEqual(result.returncode,0); self.assertIn('Rollback healthy',result.stdout); self.assert_baseline()

    def test_readiness_failure_rolls_back(self):
        self.set_mode('health-fail'); result=self.run_deploy(self.package())
        self.assertNotEqual(result.returncode,0); self.assertIn('Rollback healthy',result.stdout); self.assert_baseline()

    def test_nginx_failure_rolls_back(self):
        self.set_mode('proxy-fail'); result=self.run_deploy(self.package())
        self.assertNotEqual(result.returncode,0); self.assertIn('Rollback healthy',result.stdout); self.assert_baseline()

    def test_stale_process_rolls_back(self):
        self.set_mode('pid-stale'); result=self.run_deploy(self.package())
        self.assertNotEqual(result.returncode,0); self.assert_baseline()

    def test_rollback_failure_is_critical(self):
        self.set_mode('rollback-fail'); result=self.run_deploy(self.package())
        self.assertEqual(result.returncode,70); self.assertIn('CRITICAL',result.stdout); self.assert_baseline()

    def test_unhealthy_baseline_refuses_without_restart(self):
        self.set_mode('preflight-fail'); result=self.run_deploy(self.package())
        self.assertEqual(result.returncode,78); self.assert_baseline()
        self.assertEqual(json.loads((MOCK/'state.json').read_text())['restarts'],[])

    def test_incompatible_unit_refuses(self):
        self.set_mode('bad-unit'); self.assertEqual(self.run_deploy(self.package()).returncode,78); self.assert_baseline()

    def test_checksum_tampering_refuses(self):
        args=self.package(); args[-1]='0'*64
        self.assertNotEqual(self.run_deploy(args).returncode,0); self.assert_baseline()

    def test_dirty_or_wrong_identity_refuses(self):
        for key,value in [('sourceDirty',True),('commitSha','b'*40),('runId','999'),('runAttempt','2'),('runtimeIdentifier','linux-arm64')]:
            with self.subTest(key=key):
                self.assertNotEqual(self.run_deploy(self.package(manifest_change=lambda m:m.update({key:value}))).returncode,0); self.assert_baseline()

    def test_sensitive_and_traversal_files_refuse(self):
        for name in ('../escape','.env','certificate.pfx','key-example.xml','appsettings.Production.json','schema.sql'):
            with self.subTest(name=name):
                self.assertNotEqual(self.run_deploy(self.package(transform=lambda f:f.update({name:b'synthetic'}))).returncode,0); self.assert_baseline()

    def test_archive_link_refuses(self): self.assertNotEqual(self.run_deploy(self.package(symlink=True)).returncode,0); self.assert_baseline()
    def test_upload_link_refuses(self): self.assertNotEqual(self.run_deploy(self.package(upload_symlink=True)).returncode,0); self.assert_baseline()
    def test_duplicate_archive_member_refuses(self): self.assertNotEqual(self.run_deploy(self.package(duplicate=True)).returncode,0); self.assert_baseline()

    def test_immutable_release_cannot_be_overwritten(self):
        args=self.package(); self.assertEqual(self.run_deploy(args).returncode,0)
        self.assertEqual(self.run_deploy(args).returncode,78)

    def test_actual_published_payload_is_accepted(self):
        # Use real publish bytes with synthetic identity in this isolated fixture.
        # No resulting package/manifest leaves this disposable container.
        published=list(Path('/published').glob('fleetops-api-linux-x64-*.tar.gz'))
        self.assertEqual(len(published),1,'Mount the newly published artifact directory read-only at /published')
        args=self.package(); directory=UPLOAD/args[2]; name=f'fleetops-api-linux-x64-{SHA}.tar.gz'
        shutil.copyfile(published[0],directory/name)
        digest=hashlib.sha256((directory/name).read_bytes()).hexdigest(); args[-1]=digest
        (directory/(name+'.sha256')).write_text(f'{digest}  {name}\n')
        manifest=json.loads((directory/'release-manifest.json').read_text()); manifest['sha256']=digest
        (directory/'release-manifest.json').write_text(json.dumps(manifest))
        result=self.run_deploy(args); self.assertEqual(result.returncode,0,result.stderr)

    def test_deployment_lock(self):
        self.set_mode('hold'); args=self.package(); process=subprocess.Popen(args,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
        try:
            for _ in range(300):
                if (APP/'current').resolve().name!='baseline': break
                time.sleep(0.01)
            second=self.run_deploy(args); self.assertEqual(second.returncode,75)
            stdout,stderr=process.communicate(timeout=20); self.assertEqual(process.returncode,0,stderr)
        finally:
            if process.poll() is None: process.kill(); process.wait()

    def test_signal_rolls_back(self):
        self.set_mode('hold'); process=subprocess.Popen(self.package(),stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
        try:
            for _ in range(300):
                if (APP/'current').resolve().name!='baseline': break
                time.sleep(0.01)
            process.terminate(); process.communicate(timeout=20)
            self.assertNotEqual(process.returncode,0); self.assert_baseline()
        finally:
            if process.poll() is None: process.kill(); process.wait()
