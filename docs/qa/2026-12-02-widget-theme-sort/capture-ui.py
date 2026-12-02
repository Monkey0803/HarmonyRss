import sys,json,subprocess,pathlib,re
out=pathlib.Path(__file__).resolve().parent/'screens';out.mkdir(exist_ok=True)
def h(*args):
 r=subprocess.run(['hdc','-t','127.0.0.1:10612']+list(args),capture_output=True,text=True,timeout=25)
 if r.returncode or '[Fail]' in r.stdout:raise RuntimeError(r.stdout+r.stderr)
 return r.stdout
mode=sys.argv[1]
if mode=='capture':
 name=sys.argv[2]
 h('shell','uitest','dumpLayout','-p','/data/local/tmp/rss-capture.json');h('file','recv','/data/local/tmp/rss-capture.json',str(out/(name+'.json')))
 h('shell','snapshot_display','-f','/data/local/tmp/rss-capture.jpeg');h('file','recv','/data/local/tmp/rss-capture.jpeg',str(out/(name+'.jpeg')))
 def w(n):
  a=n.get('attributes',{})
  if a.get('text') or a.get('description'):print({k:a.get(k) for k in ['type','text','description','bounds','fontSize','opacity']})
  for c in n.get('children',[]):w(c)
 w(json.load(open(out/(name+'.json'))))
 print('Screenshot:',out/(name+'.jpeg'))
elif mode=='tap': print(h('shell','uitest','uiInput','click',sys.argv[2],sys.argv[3]))
elif mode=='long': print(h('shell','uitest','uiInput','longClick',sys.argv[2],sys.argv[3]))
elif mode=='key': print(h('shell','uitest','uiInput','keyEvent',sys.argv[2]))
elif mode=='swipe': print(h('shell','uitest','uiInput','swipe',*sys.argv[2:]))
