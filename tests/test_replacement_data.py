import importlib.util,sqlite3,tempfile,unittest
from pathlib import Path
spec=importlib.util.spec_from_file_location('replacement_portable',Path(__file__).resolve().parents[1]/'src/portable.py')
p=importlib.util.module_from_spec(spec);spec.loader.exec_module(p)
class ReplacementData(unittest.TestCase):
 def make_db(self,path,used):
  with sqlite3.connect(path) as c:
   c.execute('create table spool(id integer primary key,filament_id integer,initial_weight real,used_weight real)')
   c.execute('insert into spool values(7,3,1000,?)',(used,))
   c.execute('create table vendor(id integer primary key,name text)');c.execute("insert into vendor values(2,'fixture')")
 def test_equal_counts_do_not_hide_different_weights_and_whole_db_roundtrip(self):
  with tempfile.TemporaryDirectory() as td:
   root=Path(td);a=root/'a.db';b=root/'b.db';self.make_db(a,123);self.make_db(b,456)
   left=p.inventory_fingerprint(a);right=p.inventory_fingerprint(b)
   self.assertEqual(left['table_counts'],right['table_counts']);self.assertNotEqual(left['inventory_digest'],right['inventory_digest'])
   z=root/'backup.zip';p.create_backup(a,z,'0.27.1');p.restore_backup(z,b,'0.27.1',overwrite=True)
   self.assertEqual(p.inventory_fingerprint(b),left)
   self.assertEqual(left['spools'][0]['id'],7);self.assertEqual(left['spools'][0]['used_weight'],123)
 def test_busy_wal_restore_is_refused_without_losing_committed_inventory(self):
  with tempfile.TemporaryDirectory() as td:
   root=Path(td);a=root/'a.db';b=root/'b.db';self.make_db(a,123);self.make_db(b,456)
   z=root/'backup.zip';p.create_backup(a,z,'0.27.1')
   c=sqlite3.connect(b);c.execute('pragma journal_mode=wal');c.execute('update spool set used_weight=777');c.commit()
   # An active reader pins a WAL version and prevents truncating its committed frames.
   reader=sqlite3.connect(b);reader.execute('begin');reader.execute('select * from spool').fetchall()
   c.execute('update spool set used_weight=888');c.commit()
   try:
    with self.assertRaises((ValueError,sqlite3.OperationalError)):p.restore_backup(z,b,'0.27.1',overwrite=True)
   finally:reader.close();c.close()
   self.assertEqual(p.inventory_fingerprint(b)['spools'][0]['used_weight'],888)
   p.restore_backup(z,b,'0.27.1',overwrite=True)
   self.assertEqual(p.inventory_fingerprint(b)['spools'][0]['used_weight'],123)
if __name__=='__main__':unittest.main(verbosity=2)
