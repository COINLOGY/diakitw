import importlib.util
import unittest
from pathlib import Path
from unittest.mock import patch, MagicMock

spec=importlib.util.spec_from_file_location('probe',Path(__file__).parents[1]/'assets/server_probe.py')
p=importlib.util.module_from_spec(spec);spec.loader.exec_module(p)

class MacAi(unittest.TestCase):
 def test_cpu_uses_second_sample(self):
  self.assertEqual(p.mac_cpu('CPU usage: 1% user, 2% sys, 97% idle\nCPU usage: 20% user, 10% sys, 70% idle'),30)
  self.assertIsNone(p.mac_cpu('CPU usage: 97% idle'))
  self.assertIsNone(p.mac_cpu('CPU usage: 97% idle\nCPU usage: 120% idle'))
 def test_memory(self):
  text='Mach Virtual Memory Statistics: (page size of 16384 bytes)\nPages free: 10.\nPages inactive: 20.\nPages speculative: 5.'
  got=p.mac_memory('10000000',text,'total = 2048.00M used = 100.00M free = 1948.00M')
  self.assertEqual(got['memory_available'],35*16384)
  self.assertEqual(got['swap_total'],2048*1024**2)
  self.assertIsNone(p.mac_memory('10000000','bad','')['memory_available'])
 def test_netstat_link_only(self):
  text='Name Mtu Network Address Ipkts Ierrs Ibytes Opkts Oerrs Obytes Coll\nen0 1500 <Link#4> aa:bb:cc:dd:ee:ff 10 0 1000 20 0 2000 0\nen0 1500 192.0.2 192.0.2.1 10 - 1000 20 - 2000 -'
  self.assertEqual(p.mac_network(text),{'en0':(1000,2000)})
 def test_http_no_models_disclosed(self):
  with patch.object(p.urllib.request,'build_opener') as build:
   response=build.return_value.open.return_value.__enter__.return_value
   response.status=200;response.read.return_value=b'{"models":[{"name":"secret-model"}]}'
   self.assertEqual(p.check_http('http://127.0.0.1:11434/api/tags',True),('active',1))
   response.read.return_value=b'{"not_models":[]}'
   self.assertEqual(p.check_http('http://127.0.0.1:11434/api/tags',True),('unknown',None))
   response.read.return_value=b'x'*262145
   self.assertEqual(p.check_http('http://127.0.0.1:11434/api/tags',True),('unknown',None))
 def test_http_failure_and_auth_gate(self):
  with patch.object(p.urllib.request,'build_opener') as build:
   build.return_value.open.side_effect=OSError('offline')
   self.assertEqual(p.check_http('http://127.0.0.1:18766/ai/'),('unknown',None))
   build.return_value.open.side_effect=p.urllib.error.HTTPError('http://127.0.0.1',303,'login',None,None)
   self.assertEqual(p.check_http('http://127.0.0.1:18766/ai/'),('active',None))
   self.assertEqual(p.check_http('http://127.0.0.1:11434/api/tags',True),('failed',None))
 def test_mac_sample_schema(self):
  with patch.object(p,'command',return_value=''),patch.object(p,'check_http',side_effect=[('active',6),('active',None)]):
   got=p.mac_sample()
   self.assertEqual(got['schema'],1)
   self.assertEqual(got['model_count'],6)
   self.assertIsNone(got['temperature_celsius'])
   self.assertIsNone(got['cpu_percent'])
   self.assertEqual([x['name'] for x in got['services']],['ollama-api','chat-http'])

 def test_temperature_optional(self):
  with patch.object(p.os.path,'isfile',return_value=True),patch.object(p.os,'access',return_value=True),patch.object(p,'command',return_value='57.2°C'):
   self.assertEqual(p.mac_temperature(),57.2)
  with patch.object(p.os.path,'isfile',return_value=False):
   self.assertIsNone(p.mac_temperature())

 def test_public_https_opt_in(self):
  with patch.object(p,'command',return_value=''),patch.object(p,'check_http',side_effect=[('active',6),('active',None),('active',None)]) as check:
   got=p.mac_sample('example.invalid')
   self.assertEqual(got['services'][-1],{'name':'chat-https','state':'active'})
   self.assertEqual(check.call_args.args[0],'https://example.invalid/ai/')

if __name__=='__main__':unittest.main()
