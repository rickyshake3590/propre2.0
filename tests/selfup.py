import subprocess,os,sys,time,json,shutil,threading,http.server,plistlib,urllib.request,signal,glob
T=sys.argv[1]; U=T+'/upd'; case=sys.argv[2]; PORT=int(sys.argv[3]); d=f'{U}/{case}'; f=0
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',f'[{case}]',n,'' if c else str(x)[:400],flush=True)
shutil.rmtree(d,ignore_errors=True); os.makedirs(d+'/apps'); os.makedirs(d+'/data'); os.makedirs(d+'/www'); PUB=subprocess.run([U+'/sign','public',U+'/key'],capture_output=True,text=True).stdout.strip()
def make(v,dst,edit=None,mac='13.0'):
    subprocess.run(['ditto',U+'/base/ProPre2.0.app',dst],check=True); p=dst+'/Contents/Info.plist'; i=plistlib.load(open(p,'rb')); i.update(CFBundleIdentifier='com.propre.timers.test',CFBundleName='ProPre test',CFBundleDisplayName='ProPre test',CFBundleShortVersionString=v,ProPreUpdateKey=PUB,ProPreUpdateFeed=f'http://127.0.0.1:{PORT+1}/',LSMinimumSystemVersion=mac); [i.pop(k,None) for k in('CFBundleDocumentTypes','UTExportedTypeDeclarations','UTImportedTypeDeclarations')]; plistlib.dump(i,open(p,'wb'))
    # Its own identity and no file types: macOS must never open a test copy when somebody opens ProPre2.0 on this Mac
    if edit: edit(dst)
    subprocess.run(['codesign','--force','--sign','-',dst],check=True,capture_output=True)
A=d+'/apps/ProPre2.0.app'; make('2.12',A); real=json.load(open(T+'/timers.before.json')) if case=='good' else {'timers':[{'id':1,'name':'ONE','title':'','show_title':0,'duration_seconds':600,'type':'countdown','service_id':1}],'services':[{'id':1,'name':'One'}]}
json.dump(real,open(d+'/data/timers.json','w'))
json.dump({'propre_slide_size':'222','propre_mine':'kept'},open(d+'/data/dashboard.json','w'))
def dead(app): open(app+'/Contents/Resources/server.pl','w').write('exit 3;\n')
def otherstart(app):  # the new version brings other starting slides and settings: a Mac that has its own must not get them
    json.dump({'timers':[{'id':99,'name':'STARTER','title':'','show_title':0,'duration_seconds':60,'type':'countdown','service_id':1}],'services':[{'id':1,'name':'Starter'}]},open(app+'/Contents/Resources/timers.json','w')); json.dump({'propre_slide_size':'111','propre_starter':'1'},open(app+'/Contents/Resources/starter-settings.json','w'))
def nostart(app): open(app+'/Contents/MacOS/ProPre2.0','w').write('#!/bin/sh\nexit 4\n')
N=d+'/n/ProPre2.0.app'; os.makedirs(d+'/n'); make('2.12.0' if case=='older' else '2.13',N,{'good':otherstart,'rollback':dead,'quitdead':dead,'nostart':nostart}.get(case),'99.0' if case=='macos' else '13.0')
subprocess.run(['ditto','-c','-k','--norsrc','--keepParent',N,d+'/z.zip'],check=True); subprocess.run([U+'/sign','make',U+('/wrong' if case=='wrongkey' else '/key'),d+'/z.zip',d+'/www/a.update'],check=True)
b=open(d+'/www/a.update','rb').read()
if case=='tampered': b=b[:5000]+bytes([b[5000]^1])+b[5001:]
if case=='cut': b=b[:len(b)//2]
open(d+'/www/a.update','wb').write(b); tag=['v2.13']
class H(http.server.BaseHTTPRequestHandler):
    def log_message(s,*a): pass
    def do_GET(s):
        body=json.dumps({'tag_name':tag[0],'body':'### New\n- **Better** <b>timers</b>','assets':[{'browser_download_url':f'http://127.0.0.1:{PORT+1}/a.update'},{'browser_download_url':f'http://127.0.0.1:{PORT+1}/latest?a.dmg'}]}).encode() if s.path=='/latest' else b
        s.send_response(200); s.send_header('Content-Length',str(len(body)*(2 if case=='cut' and s.path!='/latest' else 1))); s.end_headers(); s.wfile.write(body); s.close_connection=True
threading.Thread(target=http.server.ThreadingHTTPServer(('127.0.0.1',PORT+1),H).serve_forever,daemon=True).start()
if case=='readonly': os.chmod(d+'/apps',0o555)
# The dashboard is steered through a file of steps that only this test copy has: see hook below
env={'PROPRE_PORT':str(PORT),'PROPRE_SUPPORT':d+'/data'}
def procs(): return [int(l.split()[0]) for l in subprocess.run(['ps','-axo','pid=,comm='],capture_output=True,text=True).stdout.splitlines() if l.split(None,1)[1].startswith(d+'/')and 'MacOS' in l]
def ver(): return plistlib.load(open(A+'/Contents/Info.plist','rb'))['CFBundleShortVersionString']
log=lambda: open(d+'/data/logs/app.log').read()
def until(c,s=20):
    e=time.time()+s
    while time.time()<e:
        try:
            if c(): return True
        except Exception: pass
        time.sleep(.2)
    return False
def steps(js):  # as if clicked: put in the page of the test copy
    json.dump(js,open(d+'/data/dashboard.json','w'))
def write_hook(app,js): open(app+'/Contents/Resources/js/errors.js','a').write('\n'+js); subprocess.run(['codesign','--force','--sign','-',app],check=True,capture_output=True)
click={'quit':"localStorage.setItem('propre_update_quit','1');","tick":''}
auto="setTimeout(async()=>{const z=ms=>new Promise(r=>setTimeout(r,ms));const S=n=>fetch('/api/timers/1').catch(()=>0);if(!window.webkit)return;"
later="const y=t=>[...document.querySelectorAll('#modal-actions button')].find(b=>b.textContent===t);const say=()=>webkit.messageHandlers.setup.postMessage({action:'settings-changed',values:{propre_test:document.getElementById('update-state').textContent+' | '+document.getElementById('toast').textContent}});"
if case in('quit','quitdead'): js=auto+later+"localStorage.setItem('propre_update_quit','1');document.getElementById('update-quit').checked=true;document.getElementById('update-quit').dispatchEvent(new Event('change'));for(let i=0;i<40&&!/installed when you quit/.test(document.getElementById('update-state').textContent);i++)await z(300);await say();await z(800);QuitCheck.start(true,null);await z(400);y('Quit').click()},2500)"
elif case=='cancel': js=auto+later+"document.getElementById('f-name').value='half typed';document.getElementById('update-get')?.click();await z(400);y('Update now')?.click();for(let i=0;i<60&&!y('Create and quit');i++)await z(200);y('Cancel').click();await z(800);await say()},3500)"
elif case=='running': js=auto+later+"startTimer?.(1);await z(600);document.getElementById('update-get').click();await z(600);await say()},3500)"
else: js=auto+later+"document.getElementById('update-get').click();await z(500);y('Update now')?.click();for(let i=0;i<60&&!/still have/.test(document.getElementById('update-state').textContent);i++)await z(250);await say()},3500)"
if case=='readonly': os.chmod(d+'/apps',0o755)
write_hook(A,js)
if case=='readonly': os.chmod(d+'/apps',0o555)
def said(): return json.load(open(d+'/data/dashboard.json')).get('propre_test','')
subprocess.run(['open','-g','-n','--env','PROPRE_TEST_ONE_SCREEN=1','--env',f'PROPRE_PORT={PORT}','--env',f'PROPRE_SUPPORT={d}/data',A],check=True)
try:
    if case in('good','rollback'):
        if case=='good': ok('updated and opened again by itself',until(lambda:'2.13 opened' in log() and log().count('Dashboard loaded')==2,40),log()[-900:]); time.sleep(4); ok('it is version 2.13',ver()=='2.13',ver()); ok('one copy open',len(procs())==1,procs()); ok('the new one uses the same folder',json.load(urllib.request.urlopen(f'http://127.0.0.1:{PORT}/api/timers')) is not None)
        else: ok('new version broken: the old one is back and open',until(lambda:'did not work, so this is still 2.12' in log() and log().count('Dashboard loaded')==2,85),log()[-900:]); time.sleep(2); ok('it is version 2.12',ver()=='2.12',ver()); ok('one copy open',len(procs())==1,procs())
        a=json.load(open(d+'/data/timers.json')); ok('slides unchanged',a['timers']==real['timers'],0); k=json.load(open(d+'/data/dashboard.json')); ok('own settings unchanged, nothing from the starting ones',k.get('propre_slide_size')=='222' and k.get('propre_mine')=='kept' and 'propre_starter' not in k and not os.path.exists(d+'/data/setup-not-finished'),k); ok('nothing left over',os.listdir(d+'/apps')==['ProPre2.0.app'] and not os.path.exists(d+'/data/update-result.json'),(os.listdir(d+'/apps'),os.listdir(d+'/data')))
    elif case in('quit','quitdead'):
        ok('says it installs when you quit',until(lambda:'installed when you quit' in said()),said()); ok('closed',until(lambda:not procs()),procs()); time.sleep(2); ok('new version in place, and it stays closed',ver()=='2.13' and not procs(),(ver(),procs()))
        subprocess.run(['open','-g','-n','--env','PROPRE_TEST_ONE_SCREEN=1','--env',f'PROPRE_PORT={PORT}','--env',f'PROPRE_SUPPORT={d}/data',A])
        if case=='quitdead': ok('broken version: the old one comes back by itself',until(lambda:'did not work, so this is still 2.12' in log() and log().count('Dashboard loaded')==2,85),log()[-600:]); time.sleep(1); ok('it is 2.12',ver()=='2.12',ver())
        else: ok('opened next time: works',until(lambda:'updated from 2.12' in log() and log().count('Dashboard loaded')==2),log()[-600:]); time.sleep(1); ok('nothing left over',os.listdir(d+'/apps')==['ProPre2.0.app'],os.listdir(d+'/apps'))
    else:
        want={'tampered':'not from the maker','cut':'did not finish','wrongkey':'not from the maker','older':'is not version 2.13','macos':'needs macOS 99.0','nostart':'does not start','readonly':'installer opened in your web browser','cancel':'Version 2.13 is ready','running':'"ONE" is running'}[case]
        ok('says why',until(lambda:want in said(),25),(said(),log()[-300:])); time.sleep(1); ok('still 2.12, still open, nothing left over',ver()=='2.12' and len(procs())==1 and os.listdir(d+'/apps')==['ProPre2.0.app'],(ver(),procs(),os.listdir(d+'/apps')))
        if case=='cancel': [os.kill(p,15) for p in procs()]; time.sleep(3); ok('a later quit does not install it',ver()=='2.12')
finally:
    os.chmod(d+'/apps',0o755); [os.kill(p,15) for p in procs()]; time.sleep(1.5); [os.kill(p,9) for p in procs()]
print('fails',f)
