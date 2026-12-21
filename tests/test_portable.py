import hashlib, json, sqlite3, tempfile, unittest, zipfile
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'src'))
import portable


def db(path, value='original'):
    c=sqlite3.connect(path); c.execute('create table item(value text)'); c.execute('insert into item values(?)',(value,)); c.commit(); c.close()


class PortableBackupTests(unittest.TestCase):
    def test_backup_integrity_manifest_checksums_and_restore(self):
        with tempfile.TemporaryDirectory() as d:
            d=Path(d); live=d/'spoolman.db'; out=d/'backup.zip'; target=d/'target.db'; db(live)
            receipt=portable.create_backup(live,out,'0.27.1')
            self.assertEqual(receipt['app_version'],'0.27.1')
            self.assertEqual(portable.inspect_backup(out)['sha256'],receipt['sha256'])
            portable.restore_backup(out,target,'0.27.1',overwrite=False)
            self.assertEqual(sqlite3.connect(target).execute('select value from item').fetchone()[0],'original')

    def test_restore_refuses_existing_target_without_touching_it(self):
        with tempfile.TemporaryDirectory() as d:
            d=Path(d); src=d/'src.db'; target=d/'target.db'; out=d/'b.zip'; db(src); db(target,'keep')
            portable.create_backup(src,out,'0.27.1')
            with self.assertRaises(FileExistsError): portable.restore_backup(out,target,'0.27.1',overwrite=False)
            self.assertEqual(sqlite3.connect(target).execute('select value from item').fetchone()[0],'keep')

    def test_rejects_traversal_corruption_and_version_mismatch(self):
        with tempfile.TemporaryDirectory() as d:
            d=Path(d); src=d/'src.db'; out=d/'bad.zip'; db(src)
            with zipfile.ZipFile(out,'w') as z: z.writestr('../escape','bad')
            with self.assertRaises(ValueError): portable.inspect_backup(out)
            good=d/'good.zip'; portable.create_backup(src,good,'0.27.1')
            with self.assertRaises(ValueError): portable.inspect_backup(good,expected_version='0.27.0')
            self.assertFalse((d.parent/'escape').exists())

    def test_checksum_tampering_is_rejected(self):
        with tempfile.TemporaryDirectory() as d:
            d=Path(d); src=d/'src.db'; out=d/'b.zip'; db(src); portable.create_backup(src,out,'0.27.1')
            with zipfile.ZipFile(out) as z: content={n:z.read(n) for n in z.namelist()}
            content['spoolman.db'] += b'bad'
            with zipfile.ZipFile(out,'w') as z:
                for name,data in content.items(): z.writestr(name,data)
            with self.assertRaises(ValueError): portable.inspect_backup(out)

if __name__ == '__main__': unittest.main(verbosity=2)
