"""Portable regressions for Windows handle/packaging contracts (not Windows execution)."""
import contextlib
import importlib.util
import pathlib
import sqlite3
import tempfile
import unittest
from unittest import mock

ROOT=pathlib.Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('contract_portable',ROOT/'src/portable.py')
portable=importlib.util.module_from_spec(spec); spec.loader.exec_module(portable)

class WindowsHandleContracts(unittest.TestCase):
    def test_backup_closes_sqlite_handles_before_temp_cleanup(self):
        tracked=[]
        class Connection(sqlite3.Connection):
            explicitly_closed=False
            def close(self):
                self.explicitly_closed=True
                return super().close()
        original_connect=sqlite3.connect
        original_directory=tempfile.TemporaryDirectory
        def connect(*args,**kwargs):
            kwargs['factory']=Connection
            connection=original_connect(*args,**kwargs); tracked.append(connection)
            return connection
        class Directory:
            def __init__(self,*args,**kwargs): self.inner=original_directory(*args,**kwargs)
            def __enter__(self): return self.inner.__enter__()
            def __exit__(self,*args):
                try:
                    self_inner_open=[c for c in tracked if not c.explicitly_closed]
                    if self_inner_open: raise AssertionError('SQLite handles remain open during Windows temp cleanup')
                finally: self.inner.__exit__(*args)
        with original_directory() as folder:
            folder=pathlib.Path(folder); db=folder/'source.db'
            with contextlib.closing(original_connect(db)) as c:
                c.execute('create table spool(id integer)'); c.execute('insert into spool values(1)'); c.commit()
            with mock.patch.object(portable.sqlite3,'connect',connect), mock.patch.object(portable.tempfile,'TemporaryDirectory',Directory):
                portable.create_backup(db,folder/'backup.zip','0.27.1')

    def test_restore_closes_temp_handle_before_windows_rename(self):
        with tempfile.TemporaryDirectory() as folder:
            folder=pathlib.Path(folder); db=folder/'source.db'
            with contextlib.closing(sqlite3.connect(db)) as c:
                c.execute('create table spool(id integer)'); c.commit()
            archive=folder/'backup.zip'; portable.create_backup(db,archive,'0.27.1')
            handles=[]; original_temp=tempfile.NamedTemporaryFile; original_replace=portable.os.replace
            def named(*args,**kwargs):
                handle=original_temp(*args,**kwargs); handles.append(handle); return handle
            def replace(source,destination):
                if any(pathlib.Path(h.name)==pathlib.Path(source) and not h.closed for h in handles):
                    raise AssertionError('Windows rename attempted while temp handle is open')
                return original_replace(source,destination)
            with mock.patch.object(portable.tempfile,'NamedTemporaryFile',named), mock.patch.object(portable.os,'replace',replace):
                portable.restore_backup(archive,folder/'restored.db','0.27.1')

if __name__=='__main__': unittest.main()
