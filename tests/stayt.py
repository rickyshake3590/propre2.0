import sys,time,json,subprocess,os,shutil,urllib.request
from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; d=T+'/st'; shutil.rmtree(d,ignore_errors=True); os.makedirs(d); shutil.copy(T+'/timers.before.json',d+'/timers.json'); f=0; U='http://127.0.0.1:3117/'
p=subprocess.Popen(['perl',R+'/server.pl'],env={**os.environ,'PROPRE_PORT':'3117','PROPRE_HOST':'127.0.0.1','PROPRE_DATA':d+'/timers.json','PROPRE_LINK_DATA':d+'/l.json','PROPRE_OUTPUT_DATA':d+'/o.json'},stdout=subprocess.DEVNULL); time.sleep(.8)
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:300])
def live(): time.sleep(.5); q=json.load(urllib.request.urlopen(U+'api/live')); return (q['timer'] or {}).get('id'),q['off']
try:
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; g=b.new_page(viewport={'width':1400,'height':900}); g.on('pageerror',lambda x:er.append(str(x))); g.set_default_timeout(4000); g.goto(U); time.sleep(1)
    ids=g.evaluate("topTimers().map(t=>[t.id,t.type])"); C=[i for i,t in ids if t=='countdown'][:2]; ok('nothing shown at start',live()[0] is None)
    g.evaluate(f"startTimer({C[0]})"); ok('play shows it',live()[0]==C[0]); g.evaluate(f"void restartTimer({C[0]})"); g.wait_for_timeout(200); g.locator('#modal-actions button').last.click(); ok('reset keeps it on screen',live()[0]==C[0] and not g.evaluate(f"runtime[{C[0]}].isRunning"),live())
    g.evaluate(f"startTimer({C[1]})"); ok('playing another does not swap',live()[0]==C[0]); g.evaluate(f"stopTimer({C[1]})")
    # every empty spot in the window: anything with no control, slide or row under it
    pts=g.evaluate("""()=>{const o=[];for(let x=5;x<innerWidth;x+=45)for(let y=5;y<innerHeight;y+=45){const e=document.elementFromPoint(x,y);if(e&&!e.closest('button,input,select,textarea,label,a,.preview-card,.control-row,.group-head,#pane-create,#pane-edit'))o.push([x,y])}return o}""")
    # the screen warning can come in while clicking and move everything down: look again at the moment of each click
    top0=g.evaluate("document.querySelector('.middle-panel').getBoundingClientRect().top"); hit=[]; n=0
    for x,y in pts:
        if g.evaluate("([x,y])=>!!document.elementFromPoint(x,y).closest('button,input,select,textarea,label,a,.preview-card,.control-row,.group-head,#pane-create,#pane-edit')",[x,y]): hit.append((x,y)); continue
        g.mouse.click(x,y); n+=1
    print('  clicked',n,'| no longer empty',len(hit),'| page moved by',g.evaluate("document.querySelector('.middle-panel').getBoundingClientRect().top")-top0)
    ok(f'{len(pts)} empty spots clicked, slide stays',len(pts)>50 and live()==(C[0],False),live()); g.keyboard.press('Escape'); ok('Escape keeps it',live()[0]==C[0]); c=g.locator(f'#preview-list .preview-card[data-id="{C[0]}"]'); c.click(); c.click(); ok('clicking the shown slide again keeps it',live()[0]==C[0])
    g.click('#output-switch'); ok('Output button blacks out',live()==(C[0],True),live()); g.mouse.click(*next(q for q in pts if q[1]>200 and g.evaluate("([x,y])=>!document.elementFromPoint(x,y).closest('button,input,select,textarea,label,a,.preview-card,.control-row,.group-head,#pane-create,#pane-edit')",q))); ok('still black after an empty click',live()[1]); g.click('#output-switch'); ok('Output on brings the slide back',live()==(C[0],False)); g.reload(); ok('page reload keeps it',live()[0]==C[0]); ok('no errors',not er,er); b.close()
finally: p.terminate()
print('fails',f)
