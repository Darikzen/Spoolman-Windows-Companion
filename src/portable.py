"""Portable, integrity-checked SQLite backup for Spoolman; standard library only."""
from __future__ import annotations
import hashlib, json, os, sqlite3, tempfile, zipfile
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath

DB_NAME = 'spoolman.db'
MANIFEST_NAME = 'manifest.json'


def _hash(path: Path) -> str:
    h=hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda:f.read(1024*1024),b''): h.update(block)
    return h.hexdigest()


def _validate_db(path: Path) -> None:
    if not path.is_file() or path.is_symlink(): raise ValueError('Database must be a regular file')
    uri=path.resolve().as_uri()+'?mode=ro'
    try:
        with closing(sqlite3.connect(uri,uri=True,timeout=10)) as c:
            if c.execute('PRAGMA integrity_check').fetchone()[0] != 'ok': raise ValueError('SQLite integrity_check failed')
            c.execute('SELECT name FROM sqlite_master LIMIT 1').fetchone()
    except sqlite3.DatabaseError as e: raise ValueError(f'Invalid SQLite database: {e}') from e


def create_backup(source, destination, app_version: str) -> dict:
    source=Path(source).resolve(strict=True); destination=Path(destination).absolute()
    if destination.exists(): raise FileExistsError(destination)
    if not app_version or len(app_version)>64: raise ValueError('Invalid app version')
    destination.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='spoolman-export-') as td:
        snapshot=Path(td)/DB_NAME
        try:
            with closing(sqlite3.connect(source.as_uri()+'?mode=ro',uri=True,timeout=30)) as src, closing(sqlite3.connect(snapshot)) as dst:
                src.backup(dst,pages=256,sleep=0.05)
                if dst.execute('PRAGMA integrity_check').fetchone()[0] != 'ok': raise ValueError('Snapshot integrity_check failed')
                counts={r[0]:dst.execute('SELECT count(*) FROM "'+r[0].replace('"','""')+'"').fetchone()[0]
                        for r in dst.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")}
            manifest={'format':'spoolman-portable-backup-v1','app_version':app_version,
                      'created_utc':datetime.now(timezone.utc).isoformat(),'database':DB_NAME,
                      'sha256':_hash(snapshot),'bytes':snapshot.stat().st_size,'table_counts':counts}
            with tempfile.NamedTemporaryFile(prefix='.spoolman-backup-',suffix='.zip',dir=destination.parent,delete=False) as f: temp=Path(f.name)
            try:
                with zipfile.ZipFile(temp,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=6) as z:
                    z.write(snapshot,DB_NAME); z.writestr(MANIFEST_NAME,json.dumps(manifest,sort_keys=True,indent=2)+'\n')
                inspect_backup(temp,expected_version=app_version)
                # Hard-link is atomic and refuses an existing output on supported local filesystems.
                if os.name == 'nt': os.rename(temp,destination)  # Atomic, no-overwrite on Windows, including USB/exFAT.
                else: os.link(temp,destination)
            finally: temp.unlink(missing_ok=True)
        except BaseException: raise
    return manifest


def inspect_backup(archive, expected_version: str|None=None) -> dict:
    archive=Path(archive)
    try:
        with zipfile.ZipFile(archive,'r') as z:
            infos=z.infolist(); names=[i.filename for i in infos]
            if len(names)!=2 or set(names)!={DB_NAME,MANIFEST_NAME} or len(set(names))!=2: raise ValueError('Unexpected archive members')
            for i in infos:
                p=PurePosixPath(i.filename)
                if p.is_absolute() or '..' in p.parts or '\\' in i.filename or i.flag_bits & 1: raise ValueError('Unsafe archive member')
                if (i.external_attr >> 16) & 0o170000 == 0o120000: raise ValueError('Links are not allowed')
            manifest=json.loads(z.read(MANIFEST_NAME))
            if manifest.get('format')!='spoolman-portable-backup-v1' or manifest.get('database')!=DB_NAME: raise ValueError('Unsupported backup manifest')
            if expected_version and manifest.get('app_version')!=expected_version: raise ValueError('Backup Spoolman version differs; explicit compatibility review required')
            with tempfile.TemporaryDirectory(prefix='spoolman-check-') as td:
                db=Path(td)/DB_NAME
                with db.open('xb') as f: f.write(z.read(DB_NAME))
                if db.stat().st_size!=manifest.get('bytes') or _hash(db)!=manifest.get('sha256'): raise ValueError('Database size/checksum mismatch')
                _validate_db(db)
                with closing(sqlite3.connect(db)) as c:
                    counts={r[0]:c.execute('SELECT count(*) FROM "'+r[0].replace('"','""')+'"').fetchone()[0]
                            for r in c.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")}
                if counts!=manifest.get('table_counts'): raise ValueError('Database table counts mismatch')
            return manifest
    except (zipfile.BadZipFile, json.JSONDecodeError, KeyError) as e: raise ValueError(f'Invalid portable backup: {e}') from e


def restore_backup(archive, target, expected_version: str, overwrite=False) -> dict:
    manifest=inspect_backup(archive,expected_version)
    target=Path(target).absolute(); target.parent.mkdir(parents=True,exist_ok=True)
    if target.exists() and not overwrite: raise FileExistsError(target)
    if target.is_symlink(): raise ValueError('Refusing linked restore target')
    temp=None
    try:
        with zipfile.ZipFile(archive) as z, tempfile.NamedTemporaryFile(prefix='.spoolman-restore-',dir=target.parent,delete=False) as f:
            temp=Path(f.name)
            f.write(z.read(DB_NAME)); f.flush(); os.fsync(f.fileno())
        # Windows cannot rename an open NamedTemporaryFile: close it first.
        _validate_db(temp)
        if target.exists() and not overwrite: raise FileExistsError(target)
        if target.exists():
            for suffix in ('-wal','-shm','-journal'):
                side=Path(str(target)+suffix)
                if side.is_symlink(): raise ValueError('Refusing linked SQLite sidecar')
            with closing(sqlite3.connect(target.as_uri()+'?mode=rw',uri=True,timeout=5)) as old:
                checkpoint=old.execute('PRAGMA wal_checkpoint(TRUNCATE)').fetchone()
                if checkpoint and checkpoint[0]: raise ValueError('Database is still busy; stop its owner before restore')
            for suffix in ('-wal','-shm'):
                Path(str(target)+suffix).unlink(missing_ok=True)
            if Path(str(target)+'-journal').exists(): raise ValueError('Unexpected rollback journal; restore refused')
        os.replace(temp,target)
    finally:
        if temp is not None: temp.unlink(missing_ok=True)
    return manifest


def inventory_fingerprint(database) -> dict:
    """Consistent logical comparison, not file-layout hashes or just row counts."""
    database=Path(database).resolve(strict=True)
    _validate_db(database)
    tables={}; inventory={}; spools=[]
    with closing(sqlite3.connect(database.as_uri()+'?mode=ro',uri=True,timeout=10)) as conn:
        conn.execute('BEGIN')
        names=[r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name")]
        for name in names:
            quoted='"'+name.replace('"','""')+'"'
            columns=[r[1] for r in conn.execute('PRAGMA table_info('+quoted+')')]
            rows=[]
            for row in conn.execute('SELECT * FROM '+quoted):
                values=[{'hex':v.hex()} if isinstance(v,bytes) else v for v in row]
                rows.append(dict(zip(columns,values)))
            rows.sort(key=lambda r:json.dumps(r,sort_keys=True,separators=(',',':'),ensure_ascii=True))
            tables[name]=rows
            if name in ('spool','filament','vendor'): inventory[name]=rows
            if name=='spool': spools=[{k:r[k] for k in ('id','filament_id','initial_weight','used_weight') if k in r} for r in rows]
    def checksum(value):
        return hashlib.sha256(json.dumps(value,sort_keys=True,separators=(',',':'),ensure_ascii=True).encode()).hexdigest()
    return {'digest':checksum(tables),'inventory_digest':checksum(inventory),
            'table_counts':{k:len(v) for k,v in tables.items()},'spools':spools}


if __name__ == '__main__':
    import argparse
    parser=argparse.ArgumentParser(description='Spoolman portable SQLite backup/restore')
    sub=parser.add_subparsers(dest='operation',required=True)
    ex=sub.add_parser('export'); ex.add_argument('database'); ex.add_argument('archive'); ex.add_argument('version')
    ins=sub.add_parser('inspect'); ins.add_argument('archive'); ins.add_argument('version')
    res=sub.add_parser('restore'); res.add_argument('archive'); res.add_argument('database'); res.add_argument('version'); res.add_argument('--overwrite',action='store_true')
    fp=sub.add_parser('fingerprint'); fp.add_argument('database')
    args=parser.parse_args()
    if args.operation=='fingerprint': result=inventory_fingerprint(args.database)
    elif args.operation=='export': result=create_backup(args.database,args.archive,args.version)
    elif args.operation=='inspect': result=inspect_backup(args.archive,args.version)
    else: result=restore_backup(args.archive,args.database,args.version,args.overwrite)
    print(json.dumps(result,indent=2,sort_keys=True))
