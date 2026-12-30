# Go back to an earlier day: daily copies, 14 of them, going back, undo, what is live, and names that are not files
import sys,json,os,shutil,subprocess,time,urllib.request,urllib.error,glob,datetime
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/dy'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d+'/Backups'); f=0; PT=3487; U=f'http://127.0.0.1:{PT}'
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
def call(p,b=None,m=None):
    try: return json.load(urllib.request.urlopen(urllib.request.Request(U+'/api/'+p,data=None if b is None else json.dumps(b).encode(),method=m),timeout=5))
    except urllib.error.HTTPError as e: return {'code':e.code}
mk=lambda i,n,s=1,**k:{'id':i,'name':n,'title':n,'show_title':1,'duration_seconds':600,'type':'countdown','service_id':s,'position':'middle-center',**k}
json.dump({'timers':[mk(1,'Now one'),mk(2,'Now two')],'services':[{'id':1,'name':'S'}]},open(d+'/timers.json','w'))
today=datetime.date.today(); B=d+'/Backups/'
def old(days,data):
    x=today-datetime.timedelta(days=days); p=f'{B}slides-{x}.json'; json.dump(data,open(p,'w')); t=time.mktime(x.timetuple())+14*3600; os.utime(p,(t,t))
for i in range(2,20): old(i,{'timers':[mk(1,f'Old {i}')],'services':[{'id':1,'name':'S'}],'order':[1]})
old(1,{'timers':[mk(1,'Now one'),mk(7,'Sermon',2),mk(8,'Worship',1),mk(9,'Small',2,size='extra-small')],'services':[{'id':1,'name':'S'},{'id':2,'name':'Evening'}],'order':[8,1,7,9]})
open(B+'slides-2020-01-01.json','w').write('rubbish'); p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':str(PT),'PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json','PROPRE_REMOTE_DATA':d+'/r.json'},stdout=subprocess.DEVNULL,stderr=open(d+'/err.txt','w')); time.sleep(.8)
try:
    L=call('backups'); ok('newest first, a broken one is left out',L[0]['when'][:10]==str(today-datetime.timedelta(days=1)) and len(L)==19 and L[0]['slides']==4 and L[0]['services']==2,L[:2])
    call('timers/2',{'name':'Changed'},'PUT'); fs=sorted(os.path.basename(x) for x in glob.glob(B+'*')); ok('a change makes the copy of today, and 14 stay',len(fs)==14 and fs[-1]==f'slides-{today}.json' and fs[0]==f'slides-{today-datetime.timedelta(days=13)}.json',fs)
    ok('today is the same as now',call('backups')[0]['same'] is True); ok('only names from the list',all(call('backups',{'id':x}).get('code')==404 for x in('../timers.json','timers.json','slides-2020-01-01.json','../../etc/passwd','')),0); ok('not a list, not an object',call('backups',{'id':['a']}).get('code')==404)
    with sync_playwright() as w:
        b=w.chromium.launch(); g=b.new_page(viewport={'width':1300,'height':860}); er=[]; g.on('pageerror',lambda e:er.append(str(e))); g.goto(U); g.wait_for_timeout(900); g.evaluate('selectTimer(2);startTimer(2);startTimer(1)'); g.wait_for_timeout(600)
        g.click('#output-gear'); g.click('#set-tab-files'); g.wait_for_timeout(500); rows=g.locator('#days-list .day-row'); ok('14 days, in words',rows.count()==14 and 'Today' in rows.nth(0).inner_text() and 'Yesterday' in rows.nth(1).inner_text() and '4 slides in 2 services' in rows.nth(1).inner_text() and rows.nth(0).locator('button').is_disabled(),(rows.count(),rows.nth(1).inner_text())); g.screenshot(path=T+'/dy1.png')
        rows.nth(1).locator('button').click(); g.wait_for_timeout(400); m=g.inner_text('#app-modal'); ok('asks, names the slides and warns about the live one','"Changed" is on the big screen' in m and 'Sermon' in m and 'Yesterday' in m,m); g.screenshot(path=T+'/dy2.png'); g.click('#modal-actions button:has-text("Cancel")'); g.wait_for_timeout(200); ok('Cancel changes nothing',len(call('timers'))==2)
        rows.nth(1).locator('button').click(); g.wait_for_timeout(300); g.click('#modal-actions button:has-text("Go back")'); g.wait_for_timeout(900)
        ok('the slides of that day are back, in that order',g.evaluate('timers.map(t=>t.name)')==['Worship','Now one','Sermon','Small'] and [s['name'] for s in g.evaluate('Services.all()')]==['S','Evening'],g.evaluate('timers.map(t=>t.name)')); ok('a timer that is in both runs on',g.evaluate('runtime[1].isRunning && getElapsed(1)>1')); ok('it says so','as they were' in g.inner_text('#days-note'),g.inner_text('#days-note'))
        k=call('backups'); ok('what was there is kept as well',any(x['why']=='restore' and x['slides']==2 for x in k),k[:3]); ok('and is in the list',any('Before going back' in rows.nth(i).inner_text() for i in range(3)))
        g.click('#out-close'); g.wait_for_timeout(400); g.keyboard.press('Meta+z'); g.wait_for_timeout(900); 
        if g.is_visible('#app-modal'): g.click('#modal-actions button:has-text("Undo")'); g.wait_for_timeout(700)
        ok('Cmd+Z takes it back',sorted(x['name'] for x in call('timers'))==['Changed','Now one'],[x['name'] for x in call('timers')]); g.reload(); g.wait_for_timeout(800); ok('no errors',not er and not open(d+'/err.txt').read(),(er,open(d+'/err.txt').read()))
finally: p.kill()
print('fails',f)
