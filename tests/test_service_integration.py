"""Real Spoolman worker/supervisor integration; requires exact local app/runtime env."""
import importlib.util, json, os, signal, socket, subprocess, tempfile, time, unittest, urllib.error, urllib.request
from pathlib import Path

PYTHON=os.environ.get('SPOOLMAN_TEST_PYTHON')
APP=os.environ.get('SPOOLMAN_TEST_APP')
SERVICE=Path(__file__).resolve().parents[1]/'src'/'service.py'

def fetch(url, method='GET', payload=None):
    opener=urllib.request.build_opener(urllib.request.ProxyHandler({}))
    data=None if payload is None else json.dumps(payload).encode()
    req=urllib.request.Request(url,data=data,headers={'Content-Type':'application/json'} if data else {},method=method)
    with opener.open(req,timeout=2) as r: return r.status,r.read(),dict(r.headers)

@unittest.skipUnless(PYTHON and APP, 'set SPOOLMAN_TEST_PYTHON and SPOOLMAN_TEST_APP for real Spoolman integration')
class ServiceIntegration(unittest.TestCase):
    def test_api_persistence_graceful_stop_and_killed_wrapper_worker_exit(self):
        app=Path(APP).resolve()
        with tempfile.TemporaryDirectory(prefix='spoolman-native-service-') as td:
            root=Path(td); marker=root/'enabled'; log=root/'service.log'
            with socket.socket() as reserve:
                reserve.bind(('127.0.0.1',0)); port=reserve.getsockname()[1]
            cfg={'app':str(app),'data':str(root/'data'),'logs':str(root/'logs'),'backups':str(root/'backups'),
                 'bind_addresses':['127.0.0.1'],'port':port,'cors_origin':None,'marker':str(marker),'log':str(log)}
            config=root/'config.json'; config.write_text(json.dumps(cfg)); marker.write_text('enabled')
            base=f'http://127.0.0.1:{port}'
            def start():
                p=subprocess.Popen([PYTHON,str(SERVICE),'--supervise',str(config)],cwd=app,
                    stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,start_new_session=True)
                procs.append(p)
                deadline=time.monotonic()+60
                while time.monotonic()<deadline:
                    if p.poll() is not None: raise AssertionError(f'supervisor exited: {log.read_text(errors="replace")}')
                    try:
                        status,body,_=fetch(base+'/api/v1/info')
                        if status==200 and json.loads(body)['version']=='0.27.1': return p
                    except (OSError,urllib.error.URLError): pass
                    time.sleep(.15)
                raise AssertionError(f'real Spoolman readiness timeout: {log.read_text(errors="replace")}')
            def stopped():
                deadline=time.monotonic()+15
                while time.monotonic()<deadline:
                    try: fetch(base+'/api/v1/info')
                    except (OSError,urllib.error.URLError): return True
                    time.sleep(.1)
                return False
            procs=[]
            try:
                p=start(); procs.append(p)
                status,body,_=fetch(base+'/'); self.assertEqual(status,200); self.assertIn(b'<html',body.lower())
                status,body,_=fetch(base+'/api/v1/spool'); self.assertEqual(json.loads(body),[])
                _,body,_=fetch(base+'/api/v1/vendor','POST',{'name':'installer fixture vendor'}); vendor=json.loads(body)
                _,body,_=fetch(base+'/api/v1/filament','POST',{'name':'installer fixture PLA','vendor_id':vendor['id'],'material':'PLA','density':1.24,'diameter':1.75}); filament=json.loads(body)
                _,body,_=fetch(base+'/api/v1/spool','POST',{'filament_id':filament['id'],'initial_weight':1000,'used_weight':123}); spool=json.loads(body)
                self.assertEqual(spool['remaining_weight'],877)
                marker.unlink(); p.wait(timeout=15); self.assertTrue(stopped(),'cooperative marker must stop actual listener')
                # Production replacement helpers round-trip the real Spoolman schema while stopped.
                spec=importlib.util.spec_from_file_location('spoolman_portable_integration',SERVICE.with_name('portable.py'))
                portable=importlib.util.module_from_spec(spec);spec.loader.exec_module(portable)
                database=root/'data'/'spoolman.db'
                before=portable.inventory_fingerprint(database)
                archive=root/'roundtrip.zip';portable.create_backup(database,archive,'0.27.1')
                portable.restore_backup(archive,database,'0.27.1',True)
                self.assertEqual(portable.inventory_fingerprint(database)['inventory_digest'],before['inventory_digest'])
                marker.write_text('enabled'); p=start()
                _,body,_=fetch(base+'/api/v1/spool'); rows=json.loads(body)
                self.assertEqual([(r['id'],r['remaining_weight']) for r in rows],[(spool['id'],877)])
                # Simulate Task Scheduler killing only pythonw wrapper; worker must still watch marker.
                p.terminate(); p.wait(timeout=5)
                _,body,_=fetch(base+'/api/v1/spool'); self.assertEqual(json.loads(body)[0]['id'],spool['id'])
                marker.unlink(); self.assertTrue(stopped(),'orphaned worker must release listener after marker removal')
            finally:
                marker.unlink(missing_ok=True)
                for p in procs:
                    try: os.killpg(p.pid,signal.SIGKILL)
                    except ProcessLookupError: pass
                    if p.poll() is None: p.wait(timeout=5)

if __name__=='__main__': unittest.main(verbosity=2)
