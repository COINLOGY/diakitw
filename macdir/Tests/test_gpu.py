import plistlib
import unittest
from unittest.mock import patch
from test_mac_ai_probe import p

class GPUProbe(unittest.TestCase):
    def read(self, nodes):
        with patch.object(p.subprocess, 'run') as run:
            run.return_value.stdout = plistlib.dumps(nodes)
            result = p.mac_gpus()
            self.assertLessEqual(run.call_args.kwargs['timeout'], 2)
            return result

    def test_apple(self):
        stats = {'Device Utilization %': 46, 'Renderer Utilization %': 46,
                 'Tiler Utilization %': 46}
        self.assertEqual(self.read([{'PerformanceStatistics': stats}]),
                         [dict(stats, name='Apple GPU')])

    def test_dual(self):
        cards = self.read([
            {'IOClass': 'AMD', 'PerformanceStatistics': {'GPU Activity(%)': 98,
             'Device Utilization %': 65, 'Temperature(C)': 73, 'Total Power(W)': 17,
             'inUseVidMemoryBytes': 1864384512, 'other': 'ignore'}},
            {'IOClass': 'Intel', 'PerformanceStatistics': {'Device Utilization %': 0}}])
        self.assertEqual(len(cards), 2)
        self.assertEqual(cards[0]['GPU Activity(%)'], 98)
        self.assertEqual(cards[0]['inUseVidMemoryBytes'], 1864384512)
        self.assertNotIn('other', cards[0])
        self.assertEqual(cards[1]['Device Utilization %'], 0)

    def test_unavailable(self):
        self.assertEqual(self.read([{}, {'PerformanceStatistics': {'Device Utilization %': 101}}]), [])
        with patch.object(p.subprocess, 'run', side_effect=p.subprocess.TimeoutExpired('ioreg', 1.5)):
            self.assertEqual(p.mac_gpus(), [])

    def test_duplicate_registry_id(self):
        amd = {'IOClass': 'AMDRadeonX6000_AMDNavi14GraphicsAccelerator',
               'IORegistryEntryID': 0x10000074a, 'PerformanceStatistics': {'GPU Activity(%)': 59}}
        duplicate = dict(amd, IORegistryEntryID='0x10000074a',
                         PerformanceStatistics={'GPU Activity(%)': 43})
        intel = {'IOClass': 'IntelAccelerator', 'IORegistryEntryID': 0x1000006d3,
                 'PerformanceStatistics': {'Device Utilization %': 0}}
        pci = {'model': b'AMD Radeon Pro 5500M\0', 'VRAM,totalMB': (4096).to_bytes(4, 'little'),
               'IORegistryEntryChildren': [amd]}
        with patch.object(p, 'registry_nodes', side_effect=[[amd, duplicate, intel], [pci]]):
            cards = p.mac_gpus()
        self.assertEqual([c['name'] for c in cards], ['AMD Radeon Pro 5500M', 'Intel GPU'])
        self.assertEqual(cards[0]['VRAM,totalMB'], 4096)
        self.assertEqual(cards[0]['GPU Activity(%)'], 59)

    def test_same_driver_distinct_devices(self):
        gpu = {'IOClass': 'AMD', 'PerformanceStatistics': {'GPU Activity(%)': 10}}
        self.assertEqual(len(self.read([dict(gpu, IORegistryEntryID=k) for k in (1, 2)])), 2)
        self.assertEqual(len(self.read([gpu, gpu])), 2)
        self.assertEqual(len(self.read([dict(gpu, IORegistryEntryID=1, PerformanceStatistics={}),
                                        dict(gpu, IORegistryEntryID=1)])), 1)

    def test_linux(self):
        with patch.object(p.os, 'access', return_value=True), patch.object(p, 'command',
                return_value='NVIDIA 0, 0, 32, 42, N/A\nNVIDIA 1, 96, 1024, 73, 101.5'):
            cards = p.nvidia_gpus()
            self.assertEqual(cards[1]['inUseVidMemoryBytes'], 1073741824)
            self.assertNotIn('Total Power(W)', cards[0])
            self.assertEqual(cards[1]['Device Utilization %'], 96)

if __name__ == '__main__':
    unittest.main()
