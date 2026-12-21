"""Private Spoolman worker/supervisor. No console, PATH, registry, or global state changes."""
from __future__ import annotations
import asyncio, json, os, socket, subprocess, sys, time
from pathlib import Path


def load(path):
    p=Path(path).resolve()
    cfg=json.loads(p.read_text(encoding='utf-8'))
    return p,cfg


def environment(cfg):
    app=Path(cfg['app']).resolve(); data=Path(cfg['data']).resolve()
    env={key:value for key,value in os.environ.items() if not key.startswith('SPOOLMAN_')}
    env.update({'SPOOLMAN_DIR_DATA':str(data),'SPOOLMAN_DIR_LOGS':str(Path(cfg['logs']).resolve()),
                'SPOOLMAN_DIR_BACKUPS':str(Path(cfg['backups']).resolve()),'SPOOLMAN_UPDATE_CHECK':'FALSE'})
    if cfg.get('cors_origin'): env['SPOOLMAN_CORS_ORIGIN']=cfg['cors_origin']
    else: env.pop('SPOOLMAN_CORS_ORIGIN',None)
    env['PATH']=str(Path(sys.executable).parent)+os.pathsep+env.get('PATH','')
    return app,data,env


def serve(config_path):
    path,cfg=load(config_path); app,data,env=environment(cfg)
    os.chdir(app); os.environ.update(env)
    if str(app) not in sys.path: sys.path.insert(0,str(app))
    import uvicorn
    from spoolman.main import app as application
    sockets=[]
    try:
        for host in cfg['bind_addresses']:
            sock=socket.socket(socket.AF_INET,socket.SOCK_STREAM)
            if hasattr(socket,'SO_EXCLUSIVEADDRUSE'): sock.setsockopt(socket.SOL_SOCKET,socket.SO_EXCLUSIVEADDRUSE,1)
            else: sock.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)  # Linux test fixture only; Windows always takes exclusive path.
            sock.bind((host,int(cfg['port']))); sock.listen(128); sock.setblocking(False); sockets.append(sock)
        server=uvicorn.Server(uvicorn.Config(application,host=None,port=int(cfg['port']),log_level='info',log_config=None))
        async def watch_marker():
            while not server.should_exit:
                if not Path(cfg['marker']).exists(): server.should_exit=True; break
                await asyncio.sleep(.35)
        async def main():
            watcher=asyncio.create_task(watch_marker())
            try: await server.serve(sockets=sockets)
            finally: watcher.cancel()
        asyncio.run(main())
    finally:
        for sock in sockets:
            try: sock.close()
            except OSError: pass


def supervise(config_path):
    path,cfg=load(config_path); app,data,env=environment(cfg)
    marker=Path(cfg['marker']); log=Path(cfg['log']); log.parent.mkdir(parents=True,exist_ok=True)
    while marker.exists():
        with log.open('a',encoding='utf-8') as output:
            worker_python=(Path(sys.executable).with_name('python.exe') if os.name=='nt' else Path(sys.executable))
            command=[str(worker_python),str(Path(__file__).resolve()),'--worker',str(path)]
            kwargs={'cwd':str(app),'env':env,'stdin':subprocess.DEVNULL,'stdout':output,'stderr':subprocess.STDOUT}
            if os.name=='nt': kwargs['creationflags']=getattr(subprocess,'CREATE_NO_WINDOW',0x08000000)
            child=subprocess.Popen(command,**kwargs)
            while child.poll() is None:
                # The worker watches the same marker and gracefully exits Uvicorn.
                time.sleep(.5)
        if marker.exists(): time.sleep(2)  # child failure retry; task registration also retries


if __name__=='__main__':
    if len(sys.argv)==3 and sys.argv[1]=='--worker': serve(sys.argv[2])
    elif len(sys.argv)==3 and sys.argv[1]=='--supervise': supervise(sys.argv[2])
    else: raise SystemExit('usage: service.py --worker|--supervise CONFIG.json')
