import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
d=T+'/ci'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json'); U='http://127.0.0.1:3261/'
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3261','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8)
def call(x,b=None): return json.load(urllib.request.urlopen(urllib.request.Request(U+'api/'+x,data=None if b is None else json.dumps(b).encode())))
try:
  with sync_playwright() as w:
    red=call('timers',{'name':'Up','duration_seconds':0,'type':'countup','position':'middle-center'})['id']; B=call('timers',{'name':'Altar','duration_seconds':5,'type':'altar-call','position':'middle-center','then_id':red})['id']; A=call('timers',{'name':'Five','duration_seconds':5,'type':'countdown','position':'middle-center','then_id':B})['id']
    for kind in('chromium','webkit'):
        try: b=getattr(w,kind).launch()
        except Exception as e: print('no',kind,'here:',str(e).split('\n')[0][:120]); continue
        g=b.new_page(viewport={'width':1380,'height':900}); er=[]; g.on('pageerror',lambda e:er.append(str(e))); g.set_default_timeout(4000); g.goto(U); g.wait_for_timeout(900)
        # stop everything, then the user's own flow: 5 s, 5 s, count up
        g.evaluate(f'[{A},{B},{red}].forEach(stopTimer)'); g.locator(f'.preview-card[data-id="{A}"] .scene').click(); bar=f'.scrub-bar[data-id="{A}"]'; g.locator(bar).scroll_into_view_if_needed(); g.evaluate(f'startTimer({A})'); gap=[]; seen=[]; t=time.time()
        while time.time()-t<11.5:
            if time.time()-t<4.6:
                gap.append(g.evaluate("s=>{const b=document.querySelector(s);return Math.abs(b.value/b.max-parseFloat(b.style.getPropertyValue('--p')))}",bar))
                if len(gap)==25: g.screenshot(path=T+f'/c-{kind}.png')
            x=(call('live')['timer'] or {}).get('id'); (not seen or seen[-1]!=x) and seen.append(x); time.sleep(.05)
        ok(f'{kind}: circle always at the end of the bar (worst {max(gap):.4f})',max(gap)<.002); ok(f'{kind}: 5 s, 5 s, then the count up, by itself',seen==[A,B,red],seen)
        g.evaluate(f'stopTimer({A})'); g.locator(bar).focus(); g.keyboard.press('ArrowRight'); g.keyboard.press('ArrowRight'); ok(f'{kind}: arrow keys move one second',g.evaluate(f'getElapsed({A})')==2,g.evaluate(f'getElapsed({A})')); g.evaluate(f'stopTimer({A})')
        r=g.locator(bar).bounding_box(); y=r['y']+r['height']/2; g.mouse.move(r['x']+8,y); g.mouse.down(); worst=0
        for i in range(1,30):
            g.mouse.move(r['x']+8+i*4,y); worst=max(worst,g.evaluate("s=>{const b=document.querySelector(s);return Math.abs(b.value/b.max-parseFloat(b.style.getPropertyValue('--p')))}",bar))
        g.mouse.up(); g.wait_for_timeout(100); e=g.evaluate(f'getElapsed({A})'); ok(f'{kind}: together while dragging, lands on a whole second ({e})',worst<.002 and e>0 and e==int(e),(worst,e)); g.evaluate(f'stopTimer({A})'); ok(f'{kind}: no LIVE tag, no errors',g.locator('.live-tag').count()==0 and not er,er); b.close()
finally: p.terminate()
print('fails',f)
