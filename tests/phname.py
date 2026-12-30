# The lasting name for phones: goes on with the name when it works, stays with the number when not, and changes over during use
import sys,json,os,shutil,subprocess,time,urllib.request,re
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/pn'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); f=0; PT=3488; U=f'http://127.0.0.1:{PT}'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
call=lambda p,b:json.load(urllib.request.urlopen(urllib.request.Request(U+'/api/'+p,data=json.dumps(b).encode()),timeout=5))
json.dump({'timers':[{'id':i,'name':n,'title':n,'show_title':1,'duration_seconds':600,'type':'countdown','service_id':1,'position':'middle-center'} for i,n in((1,'One'),(2,'Two'))],'services':[{'id':1,'name':'S'}]},open(d+'/timers.json','w'))
go=lambda:subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':str(PT),'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/r.json'},stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
p=go(); time.sleep(.8)
try:
  with sync_playwright() as w:
    ok('no name before there is a phone',call('remote/phones',{})['host']==''); a=call('remote/code',{}); host=a['host']; ok('a name of its own',bool(re.fullmatch(r'propre-[0-9a-f]{4}\.local',host)),host)
    b=w.chromium.launch(args=[f'--host-resolver-rules=MAP {host} 127.0.0.1']); c=b.new_context(viewport={'width':390,'height':844}); h=c.new_page(); er=[]; h.on('pageerror',lambda e:er.append(str(e)))
    h.goto(f"{U}/remote.html#pair={a['code']}"); h.wait_for_timeout(3500); ok('goes on with the name, still connected',h.url.startswith(f'http://{host}:{PT}/remote.html#key=') and h.is_visible('#remote') and h.locator('.slide').count()==2,h.url)
    tap=lambda n:(h.locator('.slide').nth(n).locator('button').first.click(),h.wait_for_timeout(900)); shown=lambda:json.load(urllib.request.urlopen(U+'/api/live',timeout=5))['timer']
    tap(0); ok('a tap works',(shown() or {}).get('id')==1,shown())
    c.route(f'http://{host}:{PT}/**',lambda r:r.abort()); h.wait_for_timeout(6500); ok('the name stops: goes on with the number, same page',h.evaluate('base')==U and h.evaluate('lost')==0 and h.url.startswith('http://'+host),(h.evaluate('base'),h.evaluate('lost'))); tap(1); ok('a tap works there too',(shown() or {}).get('id')==2,shown()); ok('the picture comes from the number',h.get_attribute('#screen','src').startswith(U),h.get_attribute('#screen','src'))
    c.unroute(f'http://{host}:{PT}/**'); c.route(U+'/**',lambda r:r.abort()); h.wait_for_timeout(6500); ok('and back to the name',h.evaluate('base')=='' and h.evaluate('lost')==0,h.evaluate('base')); c.unroute(U+'/**')
    p.kill(); p.wait(); p=go(); time.sleep(.8); a2=call('remote/code',{}); ok('the name stays the same',a2['host']==host); h.reload(); h.wait_for_timeout(1200); ok('the icon address works after opening again',h.is_visible('#remote') and h.locator('.slide').count()==2)
    b2=w.chromium.launch(args=[f'--host-resolver-rules=MAP {host} ~NOTFOUND']); q=b2.new_page(viewport={'width':390,'height':844}); q.goto(f"{U}/remote.html#pair={a2['code']}"); q.wait_for_timeout(5000); ok('a Wi-Fi without names: stays with the number and works',q.url.startswith(U) and q.is_visible('#remote') and q.evaluate('lost')==0,q.url)
    r=urllib.request.urlopen(urllib.request.Request(U+'/api/remote/state',data=json.dumps({'key':h.evaluate('key')}).encode(),headers={'Origin':'https://evil.example'})); ok('another website is not let in',r.headers.get('Access-Control-Allow-Origin') is None); ok('no errors',not er,er)
finally: p.kill()
print('fails',f)
