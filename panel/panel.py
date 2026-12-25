#!/usr/bin/env python3
import json,os,re,subprocess,time
from http.server import BaseHTTPRequestHandler,HTTPServer
prev={}
def sh(c):
 try:return subprocess.check_output(c,shell=True,text=True,timeout=5)
 except:return ""
def status():
 s={}
 s['uptime']=float(open('/proc/uptime').read().split()[0])
 s['load']=[float(x) for x in open('/proc/loadavg').read().split()[:3]]
 cpu=[int(x) for x in open('/proc/stat').readline().split()[1:]]
 idle,tot=cpu[3],sum(cpu)
 if 'cpu' in prev:
  di,dt=idle-prev['cpu'][0],tot-prev['cpu'][1]
  s['cpu_pct']=round(100*(1-di/dt),1) if dt else 0
 else:s['cpu_pct']=0
 prev['cpu']=(idle,tot)
 m=dict(l.split(':') for l in open('/proc/meminfo').read().splitlines()[:3])
 s['mem_total']=int(m['MemTotal'].split()[0])*1024
 s['mem_used']=s['mem_total']-int(m['MemAvailable'].split()[0])*1024
 st=os.statvfs('/');s['disk_total']=st.f_blocks*st.f_frsize;s['disk_used']=s['disk_total']-st.f_bavail*st.f_frsize
 rx=tx=0
 for l in open('/proc/net/dev').read().splitlines()[2:]:
  p=l.split(':')
  if p[0].strip() in ('lo',):continue
  f=p[1].split();rx+=int(f[0]);tx+=int(f[8])
 now=time.time()
 if 'net' in prev:
  dt=now-prev['net'][2];s['net_down']=int((rx-prev['net'][0])/dt);s['net_up']=int((tx-prev['net'][1])/dt)
 else:s['net_down']=s['net_up']=0
 prev['net']=(rx,tx,now);s['traffic_down']=rx;s['traffic_up']=tx
 mm=sh('mmcli -m 0 2>/dev/null')
 def g(p):
  x=re.search(p,mm);return x.group(1).strip() if x else None
 s['sim2']={'operator':g(r'operator name:\s*(.+)'),'signal':g(r'signal quality:\s*(\d+%)'),'tech':g(r'access tech:\s*(.+)'),'state':g(r'\|\s+state:\s*(.+)')}
 s['sim1']={'operator':None,'signal':None,'tech':None,'state':'empty'}
 iw=sh('iw dev wlan0 link 2>/dev/null')
 ssid=re.search(r'SSID:\s*(.+)',iw);sig=re.search(r'signal:\s*(-?\d+)',iw)
 raw=ssid.group(1).strip() if ssid else None
 try:raw=bytes(raw,'utf-8').decode('unicode_escape').encode('latin1').decode('utf-8') if raw and '\\x' in raw else raw
 except:pass
 s['wifi']={'ssid':raw,'signal':int(sig.group(1)) if sig else None}
 temps=[]
 for z in range(30):
  try:temps.append(int(open(f'/sys/class/thermal/thermal_zone{z}/temp').read())/1000)
  except:pass
 s['temp']=round(max(temps),1) if temps else None
 s['battery']=None
 s['services']={}
 for n in ['magpie','mihomo','ModemManager','docker','tailscaled']:
  s['services'][n]=sh(f'systemctl is-active {n} 2>/dev/null').strip()=='active'
 s['crashes']=sh("cat /sys/class/remoteproc/remoteproc*/recovery 2>/dev/null; grep -r . /sys/class/remoteproc/remoteproc*/state 2>/dev/null").strip()[-200:]
 ping=sh('ping -c3 -W2 223.5.5.5 2>/dev/null')
 pm=re.search(r'(\d+)% packet loss',ping);tm=re.search(r'= [\d.]+/([\d.]+)/',ping)
 s['loss_pct']=int(pm.group(1)) if pm else None;s['ping_ms']=float(tm.group(1)) if tm else None
 return s
HTML=open('/opt/mous-mi9-panel/ui.html','rb').read()
class H(BaseHTTPRequestHandler):
 def do_GET(self):
  if self.path=='/api/status':
   b=json.dumps(status()).encode();ct='application/json'
  else:b=HTML;ct='text/html; charset=utf-8'
  self.send_response(200);self.send_header('Content-Type',ct);self.send_header('Content-Length',str(len(b)));self.end_headers();self.wfile.write(b)
 def log_message(self,*a):pass
HTTPServer(('0.0.0.0',8787),H).serve_forever()
