# The phone with two linked Macs that do not have the same slides: it asks first, and it can sync them
import sys,time,json; sys.path.insert(0,sys.argv[2])
from pair import *; from playwright.sync_api import sync_playwright
R,T=sys.argv[1:3]; f=0; z=time.sleep
def ok(n,c,x=''):
    global f; f+=not c; print('PASS' if c else 'FAIL',n,'' if c else str(x)[:400],flush=True)
P=Pair(R,T+'/phsy',3508,[mk(i,f'S{i}') for i in range(1,5)],[{'id':1,'name':'One'}],None); A,B=P.a,P.b
def until(c,s=6):
    e=time.time()+s
    while time.time()<e:
        if c(): return True
        z(.1)
    return False
try:
  z(1); A.call('link/live',{'on':1}); B.call('link/live',{'on':1}); z(1)
  with sync_playwright() as w:
    b=w.chromium.launch(); er=[]; h=b.new_context(viewport={'width':390,'height':844},device_scale_factor=2,has_touch=True,is_mobile=True).new_page(); h.set_default_timeout(3000); h.on('pageerror',lambda e:er.append(str(e)))
    h.goto('http://127.0.0.1:3508/remote.html#pair='+A.call('remote/code',{})['code']); z(1.3); key=h.evaluate('key'); st=lambda:A.call('remote/state',{'key':key}); add=lambda M,n,**k:M.call('timers',{'name':n,'duration_seconds':60,'type':'countdown','position':'middle-center',**k})['id']
    names=lambda M:sorted(t['name'] for t in M.call('timers')); live=lambda M:(M.call('live')['timer'] or {}).get('name'); tap=lambda n:(h.locator('.slide',has_text=n).first.locator('.show').tap(),z(.5)); asks=lambda:h.is_visible('#ask'); bar=lambda:h.is_visible('#unsynced')
    tap('S1'); ok('the same slides: no question, no button',not asks() and not bar() and until(lambda:live(B)=='S1'))
    # this Mac is newer
    new=add(A,'New'); ok('the yellow button comes',until(bar)); tap('S2'); ok('asks once, and waits',asks() and live(A)=='S1' and 'not the same' in h.inner_text('#ask-text'),h.inner_text('#ask-text')); h.screenshot(path=T+'/sy1.png'); h.click('#ask-no'); z(.3); ok('Cancel: nothing',live(A)=='S1')
    tap('S2'); h.click('#ask-yes'); ok('Show it: both show it',until(lambda:live(A)==live(B)=='S2')); tap('S3'); ok('not asked again',not asks() and until(lambda:live(A)=='S3')); tap('New'); ok('one that is not there: asked each time',asks() and 'is not on' in h.inner_text('#ask-text')); h.click('#ask-sync'); z(.3); ok('Sync first opens the choice, nothing shown yet',h.is_visible('#sync') and live(A)=='S3'); ok('newer here: that way stands out','newer slides than' in h.inner_text('#sync-text') and h.get_attribute('#sync-mine','class')=='yes' and not h.get_attribute('#sync-theirs','class')); h.screenshot(path=T+'/sy2.png')
    h.locator('#sync button',has_text='Cancel').click(); z(.3); ok('Cancel copies nothing','New' not in names(B)); h.click('#unsynced'); h.click('#sync-mine'); ok('sent',until(lambda:names(A)==names(B)),(names(A),names(B))); ok('button gone, says so',until(lambda:not bar()) and until(lambda:'same slides now' in h.inner_text('#toast')),h.inner_text('#toast')); ok('the big screens did not change',live(A)==live(B)=='S3'); tap('New'); ok('now without a question',not asks() and until(lambda:live(B)=='New'),live(B))
    # the other Mac is newer
    add(B,'Theirs'); until(bar); tap('S1'); ok('a new difference asks again',asks()); h.click('#ask-sync'); z(.3); ok('the other way stands out',h.get_attribute('#sync-theirs','class')=='yes',h.inner_text('#sync-text')); h.click('#sync-theirs'); ok('got them',until(lambda:'Theirs' in names(A)) and until(lambda:not bar()),names(A))
    # both changed, and a service that one of them does not have
    B.on=0; s=B.call('services',{'name':'Extra'}); P.cable=False; z(5); add(A,'MineOnly'); add(B,'TheirsOnly'); P.cable=True; ok('both changed',until(lambda:(st().get('sync') or {}).get('news')=='both',12),st().get('sync')); until(bar); h.click('#unsynced'); z(.2); ok('asks which to keep, neither stands out','both have changes' in h.inner_text('#sync-text') and not h.get_attribute('#sync-mine','class') and not h.get_attribute('#sync-theirs','class'))
    add(A,'Later'); z(.1); 
    ok('an old answer is refused',A.call('remote/sync',{'key':key,'way':'mine','news':'theirs'}).get('code')==400); h.click('#sync-mine'); ok('sent, the other ones are gone there',until(lambda:names(A)==names(B) and 'Later' in names(B) and 'TheirsOnly' not in names(B)),(names(A),names(B)))
    ok('and they were backed up there',any('TheirsOnly' in open(os.path.join(r,x),errors='ignore').read() for r,_,xs in os.walk(T+'/phsy/b') for x in xs if x!='timers.json' and x.endswith('.json')),os.listdir(T+'/phsy/b'))
    # refused
    ok('same: refused',until(lambda:not st().get('sync')) and A.call('remote/sync',{'key':key,'way':'mine','news':'mine'}).get('code')==400); ok('no key: refused',A.call('remote/sync',{'key':'0'*32,'way':'mine','news':''}).get('code')==401)
    add(A,'Z'); until(lambda:st().get('sync')); ok('wrong way refused',A.call('remote/sync',{'key':key,'way':'x','news':st()['sync']['news']}).get('code')==400); A.call('link/live',{'on':0}); z(1); h.reload(); z(1.2); tap('S2'); ok('unlinked: no question, the button stays',not asks() and live(A)=='S2' and bar()); P.cable=False; ok('no cable: no button',until(lambda:not bar(),8)); ok('no errors',not er,er); b.close()
finally: P.stop()
print('fails',f)
