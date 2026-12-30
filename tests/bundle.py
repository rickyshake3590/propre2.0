import sys,time,json,subprocess,os,shutil,urllib.request,urllib.error,glob
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; ps=[]; f=0; D={}
for p in (3085,3086):
    d=D[p]=f'{T}/bu{p}'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json')
    ps.append(subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':str(p),'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL))
time.sleep(.8)
def call(p,x,b=None):
    q=urllib.request.Request(f'http://127.0.0.1:{p}/api/{x}',data=None if b is None else json.dumps(b).encode())
    try: return json.load(urllib.request.urlopen(q))
    except urllib.error.HTTPError as e: return {'code':e.code,**json.load(e)}
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400])
key=lambda ts:[{k:v for k,v in t.items() if k not in('id','inset_id','created_at','updated_at')} for t in ts]
A,B=3085,3086
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; pg=[]
    for p in (A,B):
        c=b.new_context(accept_downloads=True,viewport={'width':1300,'height':1000}); g=c.new_page(); g.set_default_timeout(5000); g.on('pageerror',lambda x:er.append(str(x))); g.goto(f'http://127.0.0.1:{p}/index.html'); pg.append(g)
    a,c=pg; time.sleep(.6)
    big=call(A,'timers',{'name':'Büg <b> 主日','title':'Hdr','type':'countdown','position':'middle-center','duration_seconds':600,'highlight':'pink','group_name':'Worship','colour':'#12ab34'}); sm=call(A,'timers',{'name':'Small','type':'countdown','position':'middle-center','duration_seconds':30})
    urllib.request.urlopen(urllib.request.Request(f'http://127.0.0.1:{A}/api/timers/{big["id"]}',data=json.dumps({'inset_id':sm['id']}).encode(),method='PUT')); time.sleep(1)
    a.reload(); time.sleep(.6); a.evaluate(f"moveTimerBy({big['id']},-1)"); ordA=a.evaluate('topTimers().map(t=>t.name)')
    a.click('#output-gear'); a.click('#set-tab-files')
    a.click('#bundle-export')
    with a.expect_download() as dl: a.click('#bp-ok')
    F=T+'/'+dl.value.suggested_filename; dl.value.save_as(F); ok('export',F.endswith('.proprev2') and len(json.load(open(F))['timers'])==10,F); a.locator('#bundle-section').scroll_into_view_if_needed(); a.screenshot(path=T+'/b1.png')
    c.evaluate(f"startTimer({call(B,'timers')[1]['id']})"); c.evaluate(f"selectTimer({call(B,'timers')[1]['id']})"); time.sleep(.5); live=call(B,'live')['timer']['id']
    c.click('#output-gear'); c.click('#set-tab-files'); 
    def imp(file):
        with c.expect_file_chooser() as fc: c.click('#bundle-import')
        fc.value.set_files(file)
    note=lambda:c.inner_text('#bundle-note')
    imp(F); time.sleep(.3); c.screenshot(path=T+'/b2.png'); c.click('#bp-cancel'); time.sleep(.3); ok('cancel changes nothing',len(call(B,'timers'))==8)
    imp(F); time.sleep(.3); c.click('#bp-ok'); time.sleep(.8); n=call(B,'timers'); ok('add',len(n)==18 and len({t['id'] for t in n})==18,len(n)); ok('running timer untouched',call(B,'live')['timer']['id']==live and call(B,'live')['isRunning'])
    imp(F); time.sleep(.3); (c.select_option('#bp-into','replace'),c.click('#bp-ok')); time.sleep(1); n=call(B,'timers'); ok('replace',len(n)==10 and sorted(map(str,key(n)))==sorted(map(str,key(call(A,'timers')))),note())
    x=[t for t in n if t['group_name']=='Worship'][0]; ok('small timer follows',[t['name'] for t in n if t['id']==x['inset_id']]==['Small']); ok('same order',c.evaluate('topTimers().map(t=>t.name)')==ordA); ok('screen cleared',not call(B,'live')['timer'])
    bk=glob.glob(D[B]+'/timers-before-import-*.json'); ok('backup of 18',len(bk)==1 and len(json.load(open(bk[0]))['timers'])==18,bk)
    c.reload(); time.sleep(.6); ok('order kept after reload',c.evaluate('topTimers().map(t=>t.name)')==ordA); c.evaluate(f"startTimer({x['id']});selectTimer({x['id']})"); time.sleep(.6); ok('imported timer works',call(B,'live')['isRunning'] and call(B,'live')['timer']['title']=='Hdr')
    c.click('#output-gear'); c.click('#set-tab-files')
    for i,bad in enumerate(['hello','{"timers":[]}','{"timers":[{"id":1}]}','{"timers":[{"id":1,"name":"a","type":"countdown","duration_seconds":0}]}','{"timers":[{"id":1,"name":"a","duration_seconds":5},{"id":1,"name":"b","duration_seconds":5}]}','{"timers":["x",null]}']):
        q=f'{T}/bad{i}.propre'; open(q,'w').write(bad); imp(q); time.sleep(.2)
        if c.is_visible('#bundle-picker'): (c.select_option('#bp-into','replace'),c.click('#bp-ok')); time.sleep(.3)
        ok('bad file %d refused'%i,note() and len(call(B,'timers'))==10 and 'is-bad' in c.get_attribute('#bundle-note','class'),note())
    r=call(B,'timers/import',{'timers':[{'id':1,'name':'p','duration_seconds':5,'inset_id':2},{'id':2,'name':'q','duration_seconds':5,'inset_id':1},{'id':3,'name':'r','duration_seconds':5,'inset_id':3,'type':'zz','colour':'javascript:'}]})['timers'][-3:]; ok('loops and odd values cleaned',sum(t['inset_id'] is not None for t in r)==1 and r[2]['inset_id'] is None and r[2]['type']=='countdown' and r[2]['colour']=='white',r)
    ok('no errors',not er,er); b.close()
finally: [p.terminate() for p in ps]
print('fails',f)
