"""Read-only Linux/macOS resource probe, executed over SSH stdin; installs nothing."""
import json
import plistlib
from xml.parsers.expat import ExpatError
import re
import platform
import urllib.request
import urllib.error
import os
from pathlib import Path
import subprocess
import sys
import time


def cpu_percent(before, after):
    if before is None or after is None or len(before)<8 or len(after)<8:
        return None
    delta=[b-a for a,b in zip(before[:8],after[:8])]
    total=sum(delta)
    if total<=0 or any(v<0 for v in delta):
        return None
    return 100.0*(total-delta[3]-delta[4])/total


def network_rates(before, after, elapsed):
    rows=[]
    for name,values in sorted(after.items()):
        rates=[]
        for i,value in enumerate(values):
            old=before.get(name)
            rates.append((value-old[i])/elapsed if old and value>=old[i] and elapsed>0 else None)
        rows.append(dict(name=name,rx_bytes_per_second=rates[0],tx_bytes_per_second=rates[1]))
    return rows


def read_cpu():
    try:
        first=Path('/proc/stat').read_text().splitlines()[0].split()
        return [int(v) for v in first[1:]] if first[0]=='cpu' else None
    except (OSError,ValueError,IndexError):
        return None


def read_network():
    try:
        out={}
        for line in Path('/proc/net/dev').read_text().splitlines()[2:]:
            name,values=line.split(':',1);parts=values.split()
            out[name.strip()]=(int(parts[0]),int(parts[8]))
        return out
    except (OSError,ValueError,IndexError):
        return {}


def memory_fields(text):
    out={}
    for line in text.splitlines():
        name,_,value=line.partition(':')
        if name not in ('MemTotal','MemAvailable','SwapTotal','SwapFree'):
            continue
        try:
            fields=value.split()
            if fields[1]!='kB':continue
            number=int(fields[0])*1024
            if number>=0:out[name]=number
        except (ValueError,IndexError):pass
    return {key:out.get(source) for key,source in [('memory_total','MemTotal'),('memory_available','MemAvailable'),('swap_total','SwapTotal'),('swap_free','SwapFree')]}


def service_state(command):
    try:
        value=subprocess.run(command,capture_output=True,text=True,timeout=2).stdout.strip()
        return value if value in ('active','inactive','failed','activating','deactivating','running','exited','restarting','paused','dead','created') else 'unknown'
    except (OSError,subprocess.TimeoutExpired):return 'unknown'


def sample(role):
    first_cpu,first_net=read_cpu(),read_network();started=time.monotonic()
    time.sleep(1)
    second_cpu,second_net=read_cpu(),read_network();elapsed=time.monotonic()-started
    result=dict(schema=1,sampled_at=time.time(),cpu_percent=cpu_percent(first_cpu,second_cpu),network=network_rates(first_net,second_net,elapsed))
    try:result.update(memory_fields(Path('/proc/meminfo').read_text()))
    except OSError:result.update(memory_fields(''))
    try:
        disk=os.statvfs('/')
        result.update(disk_total=disk.f_blocks*disk.f_frsize,disk_free=disk.f_bfree*disk.f_frsize)
    except OSError:result.update(disk_total=None,disk_free=None)
    try:result['uptime_seconds']=float(Path('/proc/uptime').read_text().split()[0])
    except (OSError,ValueError,IndexError):result['uptime_seconds']=None
    result['gpus'] = nvidia_gpus()
    units=['vpn-bot','coinlogy-admin','coinlogy-monitor'] if role=='bot' else ['docker']
    result['services']=[dict(name=name,state=service_state(['systemctl','is-active',name+'.service'])) for name in units]
    if role=='agent':
        result['services'].append(dict(name='emcx-hermes',state=service_state(['docker','inspect','--format','{{.State.Status}}','emcx-hermes'])))
    return result


def specs():
    count=os.cpu_count()
    result=dict(schema=1,sampled_at=time.time(),cpu_count=count if type(count) is int and count>0 else None)
    try:result['memory_total']=memory_fields(Path('/proc/meminfo').read_text())['memory_total']
    except OSError:result['memory_total']=None
    try:
        disk=os.statvfs('/')
        result['disk_total']=disk.f_blocks*disk.f_frsize
    except OSError:result['disk_total']=None
    return result


def command(*args, timeout=2):
    try:
        r=subprocess.run(args,capture_output=True,text=True,timeout=timeout,check=True)
        return r.stdout
    except (OSError,ValueError,subprocess.SubprocessError):
        return ''


def mac_cpu(text):
    # top's second sample reflects an interval rather than since boot.
    rows=re.findall(r'CPU usage:.*?([0-9.]+)% idle',text)
    if len(rows)<2:return None
    idle=float(rows[-1])
    return 100-idle if 0<=idle<=100 else None


def mac_memory(total, text, swap):
    out=dict(memory_total=None,memory_available=None,swap_total=None,swap_free=None)
    try:
        total=int(total.strip())
        if total>0:out['memory_total']=total
    except ValueError:pass
    page=re.search(r'page size of (\d+) bytes',text)
    if page and out['memory_total']:
        fields=dict(re.findall(r'^Pages (free|inactive|speculative):\s*(\d+)\.',text,re.M))
        if len(fields)==3:
            # Approximate reclaimable RAM, not macOS Activity Monitor's memory pressure.
            out['memory_available']=min(out['memory_total'],int(page[1])*sum(map(int,fields.values())))
    factors={'K':1024,'M':1024**2,'G':1024**3,'T':1024**4}
    for key in ('total','free'):
        match=re.search(r'\b'+key+r' = ([0-9.]+)([KMGT])',swap)
        if match:out['swap_'+key]=round(float(match[1])*factors[match[2]])
    return out


def mac_network(text):
    lines=text.splitlines()
    if not lines:return {}
    h=lines[0].split()
    try:rx,tx=h.index('Ibytes'),h.index('Obytes')
    except ValueError:return {}
    result={}
    for line in lines[1:]:
        p=line.split()
        try:
            if p[2].startswith('<Link#'):
                result[p[0].rstrip('*')]=(int(p[rx]),int(p[tx]))
        except (ValueError,IndexError):pass
    return result


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):return None


def check_http(url, ollama=False):
    # No proxy, redirects, cookies, credentials, inference or model names.
    opener=urllib.request.build_opener(urllib.request.ProxyHandler({}),NoRedirect())
    try:
        with opener.open(url,timeout=2) as response:
            if not 200<=response.status<300:return 'unknown',None
            if not ollama:return 'active',None
            data=response.read(262145)
            if len(data)>262144:return 'unknown',None
            models=json.loads(data).get('models')
            if not isinstance(models,list):return 'unknown',None
            return 'active',len(models)
    except urllib.error.HTTPError as error:
        # HTTP gate reachable, but authenticated chat/inference not tested.
        return ('active' if not ollama and error.code in (301,302,303,307,308,401,403) else 'failed'),None
    except (OSError,ValueError,AttributeError):return 'unknown',None


def registry_nodes(driver, depth):
    try:
        data = subprocess.run(['/usr/sbin/ioreg', '-a', '-r', '-c', driver,
                               '-d', str(depth), '-l'], capture_output=True,
                              timeout=1.5, check=True).stdout
        nodes = plistlib.loads(data)
    except (OSError, ValueError, subprocess.SubprocessError, plistlib.InvalidFileException, ExpatError):
        return []
    return [n for n in nodes if isinstance(n, dict)] if isinstance(nodes, list) else []


def registry_id(node):
    raw = node.get('IORegistryEntryID')
    if isinstance(raw, str):
        try:
            raw = int(raw, 0)
        except ValueError:
            return None
    return raw if type(raw) is int and raw > 0 else None


def pci_metadata():
    # Match the PCI parent to its accelerator, never by model or list order.
    result = {}
    for parent in registry_nodes('IOPCIDevice', 2):
        children = parent.get('IORegistryEntryChildren')
        if not isinstance(children, list):
            continue
        model = parent.get('model')
        if isinstance(model, bytes):
            model = model.split(b'\0')[0].decode('utf-8', 'ignore')
        total = parent.get('VRAM,totalMB')
        if isinstance(total, bytes):
            total = int.from_bytes(total[:8], 'little')
        for child in children:
            key = registry_id(child) if isinstance(child, dict) else None
            if key is not None:
                result[key] = (model, total)
    return result


def mac_gpus():
    nodes = registry_nodes('IOAccelerator', 1)
    metadata = pci_metadata() if any(registry_id(n) and 'AMD' in str(n.get('IOClass')) for n in nodes) else {}
    seen = set()
    fields = ('GPU Activity(%)', 'Device Utilization %', 'Device Utilization % at cur p-state',
              'Tiler Utilization %', 'Renderer Utilization %', 'Temperature(C)',
              'Total Power(W)', 'inUseVidMemoryBytes')
    cards = []
    for node in nodes:
        key = registry_id(node)
        if key in seen:
            continue
        stats = node.get('PerformanceStatistics')
        if not isinstance(stats, dict):
            continue
        driver = str(node.get('IOClass') or node.get('IORegistryEntryName') or 'GPU')
        if 'GPU Activity(%)' in stats or 'AMD' in driver:
            name = 'AMD Radeon'
        elif 'Intel' in driver:
            name = 'Intel GPU'
        elif 'AGX' in driver or 'Tiler Utilization %' in stats:
            name = 'Apple GPU'
        else:
            name = driver[:48]
        row = {k: stats[k] for k in fields if type(stats.get(k)) in (int, float)
               and 0 <= stats[k] <= 10**15}
        if any(row.get(k, 101) <= 100 for k in fields[:3]):
            if key is not None:
                seen.add(key)
            model, total = metadata.get(key, (None, None))
            if isinstance(model, str) and model.strip():
                name = model.strip()[:48]
            if type(total) is int and 0 < total <= 1048576:
                row['VRAM,totalMB'] = total
            cards.append(dict(row, name=name))
    return cards[:32]


def nvidia_gpus():
    tool = '/usr/bin/nvidia-smi'
    if not os.access(tool, os.X_OK):
        return []
    report = command(tool, '--query-gpu=name,utilization.gpu,memory.used,temperature.gpu,power.draw',
                     '--format=csv,noheader,nounits', timeout=1.5)
    cards = []
    for line in report.splitlines()[:32]:
        parts = [part.strip() for part in line.split(',')]
        if len(parts) != 5:
            continue
        row = {'name': parts[0][:48]}
        for key, raw in zip(('Device Utilization %', 'inUseVidMemoryBytes', 'Temperature(C)', 'Total Power(W)'), parts[1:]):
            try:
                value = float(raw)
            except ValueError:
                continue
            if 0 <= value <= 10**8:
                row[key] = value * 1048576 if key == 'inUseVidMemoryBytes' else value
        if row.get('Device Utilization %', 101) <= 100:
            cards.append(row)
    return cards


def mac_temperature():
    # Optional preinstalled read-only sensor utility. Never install, sudo or guess.
    for path in ('/usr/local/bin/osx-cpu-temp','/opt/homebrew/bin/osx-cpu-temp'):
        if not os.path.isfile(path) or not os.access(path,os.X_OK):continue
        text=command(path)
        match=re.fullmatch(r'\s*([0-9]+(?:[.,][0-9]+)?)\s*°?C\s*',text)
        if match:
            value=float(match[1].replace(',','.'))
            if 0<value<=150:return value
    return None


def mac_disk():
    try:
        disk=os.statvfs('/')
        return dict(disk_total=disk.f_blocks*disk.f_frsize,disk_free=disk.f_bfree*disk.f_frsize)
    except OSError:return dict(disk_total=None,disk_free=None)


def mac_specs():
    count=os.cpu_count()
    result=dict(schema=1,sampled_at=time.time(),cpu_count=count if type(count) is int and count>0 else None)
    total=command('/usr/sbin/sysctl','-n','hw.memsize')
    result['memory_total']=mac_memory(total,'','')['memory_total']
    result.update(mac_disk())
    return result


def mac_sample(domain=None):
    first=mac_network(command('/usr/sbin/netstat','-ibn'));started=time.monotonic()
    cpu=mac_cpu(command('/usr/bin/top','-l','2','-s','1','-n','0',timeout=5))
    second=mac_network(command('/usr/sbin/netstat','-ibn'))
    result=dict(schema=1,cpu_percent=cpu,network=network_rates(first,second,time.monotonic()-started))
    result.update(mac_memory(command('/usr/sbin/sysctl','-n','hw.memsize'),
                             command('/usr/bin/vm_stat'),command('/usr/sbin/sysctl','-n','vm.swapusage')))
    result.update(mac_disk())
    boot=re.search(r'sec = (\d+)',command('/usr/sbin/sysctl','-n','kern.boottime'))
    result['uptime_seconds']=max(0,time.time()-int(boot[1])) if boot else None
    # macOS has no universally available unprivileged Celsius sensor.
    result['gpus'] = mac_gpus()
    result['temperature_celsius']=mac_temperature()
    ollama,count=check_http('http://127.0.0.1:11434/api/tags',ollama=True)
    chat,_=check_http('http://127.0.0.1:18766/ai/')
    result['model_count']=count
    result['services']=[dict(name='ollama-api',state=ollama),dict(name='chat-http',state=chat)]
    if domain:
        public,_=check_http('https://'+domain+'/ai/')
        result['services'].append(dict(name='chat-https',state=public))
    result['sampled_at']=time.time()
    return result


if __name__=='__main__':
    if len(sys.argv) not in (2,3) or sys.argv[1] not in ('bot','agent','mac-ai'):
        raise SystemExit('Expected role bot, agent or mac-ai and optional specs')
    arg=sys.argv[2] if len(sys.argv)==3 else None
    if arg not in (None,'specs') and (sys.argv[1]!='mac-ai' or len(arg)>253 or not re.fullmatch(r'[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+',arg)):
        raise SystemExit('Invalid probe argument')
    if sys.argv[1]=='mac-ai':
        if platform.system()!='Darwin':raise SystemExit('mac-ai requires macOS')
        result=mac_specs() if arg=='specs' else mac_sample(arg)
    else:
        result=specs() if arg=='specs' else sample(sys.argv[1])
    print(json.dumps(result,allow_nan=False))
