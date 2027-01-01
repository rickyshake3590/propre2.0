# Linked Macs: the reminder after a change, and the switch that sends changes by itself
import sys,time,json; sys.path.insert(0,sys.argv[2])
from pair import *; from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; z=time.sleep
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400],flush=True)
P=Pair(R,T+'/ksy',3580,[mk(i,f'S{i}') for i in range(1,5)],[{'id':1,'name':'One'}],None); A,B=P.a,P.b
def until(c,s=7):
    e=time.time()+s
    while time.time()<e:
        if c(): return True
        z(.1)
    return False
try:
  z(1); A.call('link/live',{'on':1}); B.call('link/live',{'on':1}); z(1)
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; C=lambda p:b.new_context(viewport={'width':1440,'height':900}).new_page(); g,h=C(0),C(1)
    for x,p in((g,3580),(h,3581)): x.on('pageerror',lambda e:er.append(str(e))); x.set_default_timeout(3000); x.goto(f'http://127.0.0.1:{p}/')
    g.evaluate("window.addEventListener('propre-link',e=>{window.LK=e.detail})"); lk=lambda:g.evaluate('window.LK||{}')
    z(1.5); L=lambda M,i:next((t['duration_seconds'] for t in M.call('timers') if t['id']==i),None); toast=lambda x:x.inner_text('#toast') if x.is_visible('#toast') else ''; live=lambda M:(M.call('live')['timer'] or {}).get('name')
    def quick(x,i,v): x.keyboard.down('Meta'); c=x.locator(f'.preview-card[data-id="{i}"] .scene'); c.click(); z(.08); c.click(); x.keyboard.up('Meta'); z(.2); x.keyboard.type(v); x.keyboard.press('Enter'); z(.3)
    g.locator('.preview-card[data-id="1"] .scene').click(); ok('linked',until(lambda:live(A)==live(B)=='S1')); ok('the same: no reminder',not toast(g))
    quick(g,2,'1500'); ok('a change reminds, here',until(lambda:'does not have your change' in toast(g)),toast(g)); ok('not on the other Mac','does not have' not in toast(h)); ok('nothing is copied by itself',L(A,2)==900 and L(B,2)==600); g.screenshot(path=T+'/ks1.png')
    g.click('#toast button'); ok('Sync now sends it',until(lambda:L(B,2)==900),L(B,2)); ok('says so',until(lambda:'Synced with' in toast(g)),toast(g)); ok('the big screens stay',live(A)==live(B)=='S1')
    z(3.5); quick(g,3,'1100'); until(lambda:'does not have' in toast(g)); g.evaluate('Toast.hide&&Toast.hide()'); g.evaluate("document.getElementById('toast').hidden=true"); g.locator('.preview-card[data-id="4"] .scene').click(); z(.4); ok('the next slide that is shown: once more, and it is shown at once','still has the old' in toast(g) and live(A)=='S4',(toast(g),live(A))); g.evaluate("document.getElementById('toast').hidden=true"); g.locator('.preview-card[data-id="1"] .scene').click(); z(.4); ok('and then no more',not toast(g),toast(g))
    # the switch
    g.evaluate("document.getElementById('link-keep').click()"); ok('switched on: sends what is waiting',until(lambda:L(B,3)==660),L(B,3)); g.evaluate('startTimer(1)'); z(.6); e=g.evaluate('getElapsed(1)'); quick(g,2,'2000'); ok('a change goes by itself',until(lambda:L(B,2)==1200),L(B,2)); ok('without a message',not toast(g),toast(g)); ok('the running timer goes on, on both',g.evaluate('runtime[1].isRunning&&getElapsed(1)')>e and h.evaluate('runtime[1].isRunning') and abs(g.evaluate('getElapsed(1)')-h.evaluate('getElapsed(1)'))<.5)
    for i,v in((2,'100'),(3,'200'),(4,'300')): quick(g,i,v)
    ok('several quick changes',until(lambda:[L(B,i) for i in(2,3,4)]==[60,120,180]),[L(B,i) for i in(2,3,4)]); z(1); ok('both are the same after it',lk().get('differ') is False)
    g.keyboard.press('Meta+z'); ok('undo goes along',until(lambda:L(A,4)==L(B,4)!=180),(L(A,4),L(B,4)))
    z(1); quick(h,2,'700'); ok('the other Mac has its own switch: off there, so it reminds',until(lambda:'does not have your change' in toast(h)) and L(A,2)==60,toast(h)); h.click('#toast button'); ok('and sends',until(lambda:L(A,2)==420),L(A,2))
    # both changed: never by itself
    z(2); P.cable=False; z(5); A.call('timers',{'name':'Mine','duration_seconds':60,'type':'countdown','position':'middle-center'}); B.call('timers',{'name':'Theirs','duration_seconds':60,'type':'countdown','position':'middle-center'}); P.cable=True; ok('both changed',until(lambda:lk().get('news')=='both',12),lk().get('news')); z(4); N=lambda M:{t['name'] for t in M.call('timers')}; ok('nothing is copied: a person chooses','Mine' not in N(B) and 'Theirs' not in N(A) and 'Mine' in N(A) and 'Theirs' in N(B),(N(A),N(B)))
    A.call('link/fetch',{}); z(2); A.call('link/live',{'on':0}); z(.8); quick(g,2,'1000'); z(4); ok('unlinked: nothing is sent, and no reminder',L(A,2)==600 and L(B,2)!=600 and 'Sync now' not in toast(g),(L(A,2),L(B,2),toast(g)))
    g.reload(); z(1.2); ok('the switch is remembered',g.evaluate("document.getElementById('link-keep').checked")); g.evaluate("SettingsPanel.openAt('link-section')"); z(.5); g.screenshot(path=T+'/ks2.png'); ok('no errors',not er,er); b.close()
finally: P.stop()
print('fails',f)
