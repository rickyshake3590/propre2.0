# Attacks: a website open on this Mac, a web address pointed at this Mac, files outside the app, and names with code in them
import sys,json,os,shutil,subprocess,time,http.client,http.server,threading
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/at'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); f=0; PT=3492
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
X='"><img src=x onerror="window.PWN=1;top.PWN=1">\'</script><script>window.PWN=1</script>'
mk=lambda i,**k:{'id':i,'name':X[:200],'title':X[:200],'show_title':1,'duration_seconds':600,'type':'countdown','service_id':1,'position':'middle-center','group_name':X[:40],**k}
json.dump({'timers':[mk(1),mk(2,type='altar-call'),mk(3,message=X[:200])],'services':[{'id':1,'name':X[:40]}]},open(d+'/timers.json','w'))
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':str(PT),'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/r.json'},stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL); time.sleep(.8)
def ask(m,path,h={},b=None):
    c=http.client.HTTPConnection('127.0.0.1',PT,timeout=5); c.putrequest(m,path,skip_host='Host' in h,skip_accept_encoding=True); [c.putheader(k,v) for k,v in h.items()]; b=(b or '').encode(); c.putheader('Content-Length',str(len(b))); c.endheaders(b); r=c.getresponse(); return r.status,r.read().decode('utf8','replace')
count=lambda:len(json.loads(ask('GET','/api/timers')[1])); me=f'127.0.0.1:{PT}'; new=json.dumps({'name':'N','duration_seconds':60,'type':'countdown','position':'middle-center'})
class E(http.server.BaseHTTPRequestHandler):
    def log_message(s,*a): pass
    def do_GET(s): s.send_response(200); s.send_header('Content-Type','text/html'); s.end_headers(); s.wfile.write(b'evil')
E_=http.server.ThreadingHTTPServer(('127.0.0.1',PT+1),E); threading.Thread(target=E_.serve_forever,daemon=True).start()
try:
    ok('own page may',ask('POST','/api/timers',{'Origin':'http://'+me},new)[0]==201); n=count()
    for what,h in(('a website',{'Origin':'https://evil.example'}),('a page without a name',{'Origin':'null'}),('another port',{'Origin':f'http://127.0.0.1:{PT+1}'}),('an address pointed here',{'Host':f'evil.example:{PT}','Origin':f'http://evil.example:{PT}'}),('the same, without Origin',{'Host':'evil.example'})):
        r=[ask('POST','/api/timers',h,new)[0],ask('DELETE','/api/timers/1',h)[0],ask('POST','/api/session',h,'{}')[0],ask('POST','/api/remote/code',h,'{}')[0],ask('GET','/api/timers',h)[0],ask('GET','/api/backups',h)[0],ask('POST','/api/backups',h,'{}')[0],ask('POST','/api/output/screen',h,'{"closed":true}')[0],ask('GET','/',h)[0]]; ok(what+' may not',all(x==403 for x in r),r)
    ok('nothing changed',count()==n,count())
    r=[ask('GET',x)[0] for x in('/../server.pl','/%2e%2e/server.pl','/js/%2e%2e/%2e%2e/etc/passwd','/server.pl','/app/main.swift','//etc/passwd','/r.json')]; ok('no files outside, no code',all(x in(403,404) for x in r),r)
    with sync_playwright() as w:
        c=w.chromium.launch().new_context(viewport={'width':1440,'height':900}); e=c.new_page(); e.goto(f'http://127.0.0.1:{PT+1}/')
        e.evaluate(f"async()=>{{for(const m of ['POST']){{try{{await fetch('http://{me}/api/timers',{{method:m,mode:'no-cors',body:{json.dumps(new)}}})}}catch(e){{}}}}}}"); ok('real browser, another website: nothing changed',count()==n,count())
        g=c.new_page(); er=[]; g.on('pageerror',lambda x:er.append(str(x))); g.goto('http://'+me); g.wait_for_timeout(900); g.evaluate('selectTimer(1)'); g.wait_for_timeout(300)
        g.evaluate("showTab('edit');editTarget=1;renderEditor(true)"); g.locator('.preview-card').first.click(button='right'); g.wait_for_timeout(200); g.keyboard.press('Escape')
        for b in('#group-add','#settings-btn'):
            if g.locator(b).count() and g.locator(b).first.is_visible(): g.locator(b).first.click(); g.wait_for_timeout(200)
        g.wait_for_timeout(400); ok('dashboard: code in a name does nothing',g.evaluate('window.PWN')is None and g.locator('img[src=x]').count()==0)
        o=c.new_page(); o.goto(f'http://{me}/output.html'); o.wait_for_timeout(1200); ok('big screen: the same, and it shows as text',o.evaluate('window.PWN')is None and o.locator('img[src=x]').count()==0 and 'onerror' in o.inner_text('#stage'),o.inner_text('#stage'))
        code=json.loads(ask('POST','/api/remote/code',{},'{}')[1])['code']; q=c.new_page(); q.goto(f'http://{me}/remote.html#pair={code}'); q.wait_for_timeout(1500); ok('phone: the same',q.evaluate('window.PWN')is None and q.locator('img[src=x]').count()==0 and 'onerror' in q.inner_text('body'),q.inner_text('body')[:150]); ok('no errors',not er,er)
finally: p.terminate(); E_.shutdown()
print('fails',f)
