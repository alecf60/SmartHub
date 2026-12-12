import os, sys, json, shutil, tempfile, zipfile, hashlib, urllib.request, threading, queue, logging, re
from pathlib import Path, PurePosixPath
import tkinter as tk
from tkinter import ttk, filedialog, messagebox, simpledialog
import reporting
import hub_update
import farm_service
HUB_VERSION="1.1.2"
ROOT=Path(os.environ.get('LOCALAPPDATA',str(Path.home())))/'SmartHub'
ROOT.mkdir(parents=True,exist_ok=True)
logging.basicConfig(filename=ROOT/'hub.log',level=logging.INFO,format='%(asctime)s %(levelname)s %(message)s')
NAMES=('SmartPath','SmartSort','SmartFarm')

def catalog_names(manifest):
    if not isinstance(manifest,dict): raise ValueError('Invalid addon catalog')
    return tuple(n for n,e in manifest.items() if re.fullmatch(r'Smart[A-Za-z0-9_]{1,40}',n) and n!='SmartAuction' and isinstance(e,dict) and isinstance(e.get('version'),str) and ('patches' in e or 'path' in e))
BASE='https://raw.githubusercontent.com/alecf60/SmartHub/refs/heads/main/'
DEFAULT=r'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns'

def load():
    try: return json.loads((ROOT/'settings.json').read_text())
    except (OSError,ValueError): return {}
def save(cfg):
    p=ROOT/'settings.tmp'; p.write_text(json.dumps(cfg,indent=2)); p.replace(ROOT/'settings.json')
def fetch(url):
    with urllib.request.urlopen(url,timeout=30) as r: return r.read()
def version(folder,name):
    try:
        s=(folder/name/(name+'.toc')).read_text(encoding='utf-8-sig',errors='replace')
        return re.search(r'^##\s*Version:\s*(.+)$',s,re.M).group(1).strip()
    except (OSError,AttributeError): return 'Not installed'
def unpack(data,dest,name):
    import io
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for f in z.infolist():
            p=PurePosixPath(f.filename)
            if not p.parts or p.parts[0]!=name or any(x in ('..','.') or ':' in x or '\\' in x for x in p.parts) or p.is_absolute() or (f.external_attr>>16)&0o170000==0o120000: raise ValueError('Unsafe archive entry')
            target=dest.joinpath(*p.parts)
            if f.is_dir(): target.mkdir(parents=True,exist_ok=True)
            else:
                target.parent.mkdir(parents=True,exist_ok=True)
                with z.open(f) as src,target.open('wb') as out: shutil.copyfileobj(src,out)
    if not (dest/name/(name+'.toc')).is_file(): raise ValueError('Missing TOC')
def replace(folder,name,source):
    with farm_service.LOCK:
        return _replace(folder,name,source)
def _replace(folder,name,source):
    import time
    if name not in NAMES or not folder.is_dir() or folder.name.lower()!='addons': raise ValueError('Invalid addon destination')
    target=folder/name
    if target.is_symlink(): raise ValueError('Refusing symlink')
    backups=ROOT/'backups'/name; backups.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.smarthub-',dir=folder.parent) as tmp:
        stage=Path(tmp)/'new'; old=Path(tmp)/'old'; shutil.copytree(source,stage)
        if name=='SmartFarm': farm_service.preserve(ROOT,target,stage)
        if target.exists():
            backup=backups/str(time.time_ns()); shutil.copytree(target,backup)
            target.rename(old)
        try: stage.rename(target)
        except Exception:
            if old.exists(): old.rename(target)
            raise
    for p in sorted(backups.iterdir(),reverse=True)[3:]: shutil.rmtree(p)
def update(folder,name,entry):
    if name=='SmartFarm' and 'patches' in entry and 'path' in entry:
        try: return _update(folder,name,entry)
        except (ValueError,FileNotFoundError):
            fallback={k:v for k,v in entry.items() if k not in ('patches','base_version')}
            return _update(folder,name,fallback)
    return _update(folder,name,entry)
def _update(folder,name,entry):
    if version(folder,name)==entry['version']: return 'Already current'
    if 'patches' in entry:
        if version(folder,name)!=entry['base_version']: raise ValueError('Patch requires '+entry['base_version'])
        with tempfile.TemporaryDirectory() as t:
            dest=Path(t); source=dest/name; shutil.copytree(folder/name,source)
            for patch in entry['patches']:
                rel=PurePosixPath(patch['file'])
                if rel.is_absolute() or not rel.parts or any(x in ('..','.') or ':' in x or chr(92) in x for x in rel.parts): raise ValueError('Unsafe patch path')
                target=source.joinpath(*rel.parts)
                old=target.read_bytes() if target.exists() else b''
                if hashlib.sha256(old).hexdigest()!=patch['before']: raise ValueError('Unexpected source: '+str(rel))
                data=patch['text'].encode('utf-8') if 'text' in patch else fetch(BASE+patch['path'])
                if hashlib.sha256(data).hexdigest()!=patch['after']: raise ValueError('Patch checksum mismatch')
                target.parent.mkdir(parents=True,exist_ok=True); target.write_bytes(data)
            if version(dest,name)!=entry['version']: raise ValueError('Version mismatch')
            replace(folder,name,source)
        return 'Updated to '+entry['version']
    path=entry['path']
    if not re.fullmatch(r'releases/[A-Za-z0-9_.-]+\.zip',path): raise ValueError('Invalid release path')
    data=fetch(BASE+path)
    if hashlib.sha256(data).hexdigest()!=entry['sha256']: raise ValueError('Checksum mismatch')
    with tempfile.TemporaryDirectory() as t:
        dest=Path(t); unpack(data,dest,name)
        if version(dest,name)!=entry['version']: raise ValueError('Version mismatch')
        replace(folder,name,dest/name)
    return 'Updated to '+entry['version']
def managed_names(cfg):
    removed=set(cfg.get('uninstalled',[]))
    return tuple(n for n in NAMES if n not in removed)

def safe_target(root, target):
    # Never traverse junctions or symbolic links when removing files.
    root=Path(root).absolute(); target=Path(target).absolute()
    rel=target.relative_to(root)
    if not rel.parts or '..' in rel.parts: raise ValueError('Invalid deletion target')
    for p in [*reversed(root.parents),root,*[root.joinpath(*rel.parts[:i]) for i in range(1,len(rel.parts)+1)]]:
        if p.is_symlink() or (p.exists() and getattr(p.lstat(),'st_file_attributes',0)&0x400):
            raise ValueError('Refusing linked path: '+str(p))
    if target.exists() and target.is_dir():
        for base,dirs,files in os.walk(target,followlinks=False):
            for name in dirs+files:
                child=Path(base)/name
                if child.is_symlink() or getattr(child.lstat(),'st_file_attributes',0)&0x400:
                    raise ValueError('Refusing linked path: '+str(child))
    return target

def uninstall_targets(folder,name,delete_settings=False):
    folder=Path(folder)
    if name not in NAMES or not folder.is_dir() or folder.name.lower()!='addons' or folder.parent.name.lower()!='interface':
        raise ValueError('Choose a valid WoW Interface/AddOns folder first')
    targets=[safe_target(folder,folder/name),safe_target(ROOT,ROOT/'backups'/name)]
    if delete_settings:
        account=folder.parent.parent/'WTF'/'Account'
        if account.is_dir():
            for base,dirs,files in os.walk(account,followlinks=False):
                dirs[:]=[d for d in dirs if not (Path(base)/d).is_symlink() and not getattr((Path(base)/d).lstat(),'st_file_attributes',0)&0x400]
                if Path(base).name.lower()=='savedvariables':
                    for f in files:
                        if f.lower() in ((name+'.lua').lower(),(name+'.lua.bak').lower()):
                            targets.append(safe_target(account,Path(base)/f))
    return targets

class App:
    def __init__(self):
        global NAMES
        self.cfg=load(); NAMES=tuple(dict.fromkeys((*NAMES,*(n for n in self.cfg.get("catalog",[]) if isinstance(n,str) and re.fullmatch(r"Smart[A-Za-z0-9_]{1,40}",n) and n!="SmartAuction")))); self.root=tk.Tk();
        try: self.root.iconbitmap(str(Path(__file__).parent/'SmartHub.ico'))
        except tk.TclError: pass
        self.root.title('SmartHub '+HUB_VERSION); self.root.geometry('1120x730'); self.root.minsize(900,620)
        self.window_save_job=None; self.restore_window()
        self.q=queue.Queue(); self.farm=farm_service.Service(ROOT,lambda msg:self.q.put(("farm",msg))); self.reporting_busy=False; self.busy=False; self.tray=None; self.closing=False
        self.path=tk.StringVar(value=self.cfg.get('path',DEFAULT)); self.auto=tk.BooleanVar(value=self.cfg.get('auto',True)); self.start=tk.BooleanVar(value=self.cfg.get('startup',False))
        self.bg='#0c1412'; self.panel='#17241f'; self.fg='#f0f3eb'; self.green='#a4e95b'; self.gold='#e2cb89'; self.root.configure(bg=self.bg)
        style=ttk.Style(); style.theme_use('clam')
        style.configure('TFrame',background=self.bg); style.configure('TLabel',background=self.bg,foreground=self.fg,font=('Segoe UI',11)); style.configure('TButton',background='#29422a',foreground=self.fg,bordercolor='#587346',padding=8,font=('Segoe UI',10)); style.map('TButton',background=[('active','#427b29')]); style.configure('TCheckbutton',background=self.panel,foreground=self.fg,font=('Segoe UI',11)); style.map('TCheckbutton',background=[('active',self.panel)],foreground=[('active',self.green)]); style.configure('Vertical.TScrollbar',background='#35483a',troughcolor='#0c1412',bordercolor='#0c1412',arrowcolor='#a4b49d'); style.configure('TEntry',fieldbackground='#263431',foreground=self.fg)
        style.layout('Hub.Vertical.TScrollbar',[('Vertical.Scrollbar.trough',{'sticky':'ns','children':[('Vertical.Scrollbar.thumb',{'expand':1,'sticky':'nswe'})]})])
        style.configure('Hub.Vertical.TScrollbar',background='#43574b',troughcolor='#101916',bordercolor='#101916',lightcolor='#43574b',darkcolor='#43574b',relief='flat',width=12,arrowsize=12)
        style.map('Hub.Vertical.TScrollbar',background=[('pressed','#78966b'),('active','#607c59')],lightcolor=[('active','#607c59')],darkcolor=[('active','#607c59')])
        self.images={}; self.labels={}; self.details={}; self.nav={}; self.page='Dashboard'
        shell=tk.Frame(self.root,bg=self.bg); shell.pack(fill='both',expand=True)
        side=tk.Frame(shell,bg='#101b18',width=205,highlightbackground='#42523a',highlightthickness=1); side.pack(side='left',fill='y'); side.pack_propagate(False)
        self.art(side,'shield.png',44,46).pack(pady=(14,10))
        for name,symbol in [('Dashboard','⌂'),('My Addons','◇'),('Updates','↻'),('Backups','▤'),('Settings','⚙'),('Logs','≡')]:
            btn=self.button(side,symbol+'   '+name,lambda n=name:self.show_page(n),nav=True); btn.pack(fill='x',padx=9,pady=3); self.nav[name]=btn
        self.art(side,'sidebar.png',203,360).pack(side='bottom',fill='x')
        right=tk.Frame(shell,bg=self.bg); right.pack(side='left',fill='both',expand=True)
        self.status=ttk.Label(right,text='Ready',wraplength=600); self.status.pack(side='bottom',fill='x',padx=16,pady=8)
        self.canvas=tk.Canvas(right,bg=self.bg,highlightthickness=0); scroll=ttk.Scrollbar(right,orient='vertical',style='Hub.Vertical.TScrollbar',command=self.canvas.yview); scroll.pack(side='right',fill='y'); self.canvas.pack(side='left',fill='both',expand=True); self.canvas.configure(yscrollcommand=scroll.set)
        self.content=tk.Frame(self.canvas,bg=self.bg); self.window=self.canvas.create_window((0,0),window=self.content,anchor='nw'); self.content.bind('<Configure>',lambda e:self.canvas.configure(scrollregion=self.canvas.bbox('all'))); self.canvas.bind('<Configure>',lambda e:(self.canvas.itemconfigure(self.window,width=e.width),self.status.configure(wraplength=max(300,e.width-32))))
        self.root.bind_all('<MouseWheel>',lambda e:self.canvas.yview_scroll(-int(e.delta/120),'units'))
        self.show_page('Dashboard'); self.root.after(100,self.dark_title); self.root.bind('<FocusIn>',lambda e:self.root.after_idle(self.dark_title) if e.widget==self.root else None,add='+'); self.root.protocol('WM_DELETE_WINDOW',self.hide); self.root.after(250,self.poll); self.root.after(1000,self.tick)
        self.root.bind('<Configure>',self.window_changed,add='+')
        if '--tray' in sys.argv: self.root.after_idle(self.hide)
    def restore_window(self):
        g=self.cfg.get('window_geometry','')
        m=re.fullmatch(r'(\d+)x(\d+)([+-]\d+)([+-]\d+)',str(g))
        if m:
            w,h,x,y=map(int,m.groups()); w=max(900,w); h=max(620,h)
            visible=False
            if os.name=='nt':
                try:
                    import ctypes
                    from ctypes import wintypes
                    rect=wintypes.RECT(x,y,x+min(w,120),y+min(h,60))
                    visible=bool(ctypes.windll.user32.MonitorFromRect(ctypes.byref(rect),0))
                except Exception: pass
            else: visible=0<=x<self.root.winfo_screenwidth()-80 and 0<=y<self.root.winfo_screenheight()-40
            if not visible: x=y=40; w=min(w,max(900,self.root.winfo_screenwidth()-80)); h=min(h,max(620,self.root.winfo_screenheight()-80))
            # Tk negative offsets are relative to the far edge; use + followed by signed coordinate.
            self.root.geometry(f'{w}x{h}+{x}+{y}')
        if self.cfg.get('window_maximized'):
            try: self.root.state('zoomed')
            except tk.TclError: pass
    def window_changed(self,event):
        if event.widget is not self.root: return
        if self.window_save_job is not None: self.root.after_cancel(self.window_save_job)
        self.window_save_job=self.root.after(350,self.remember_window)
    def remember_window(self):
        if self.window_save_job is not None:
            self.root.after_cancel(self.window_save_job); self.window_save_job=None
        state=self.root.state()
        if state not in ('normal','zoomed'): return
        if state=='normal':
            g=f'{self.root.winfo_width()}x{self.root.winfo_height()}{self.root.winfo_x():+d}{self.root.winfo_y():+d}'
            if self.root.winfo_width()>1 and self.root.winfo_height()>1: self.cfg['window_geometry']=g
        self.cfg['window_maximized']=state=='zoomed'
        try: save(self.cfg)
        except OSError: logging.exception('Could not save window placement')
    def addon_icon(self,name):
        custom=ROOT/"icons"/(name+".png")
        if custom.is_file(): return str(custom)
        return {"SmartPath":"path.png","SmartSort":"sort.png"}.get(name,"shield.png")
    def art(self,parent,file,w,h):
        from PIL import Image,ImageTk
        key=(file,w,h)
        if key not in self.images: self.images[key]=ImageTk.PhotoImage(__import__('PIL.ImageOps',fromlist=['contain']).contain(Image.open(Path(__file__).parent/file).convert('RGBA'),(w,h),Image.Resampling.LANCZOS))
        return tk.Label(parent,image=self.images[key],bg=self.bg,bd=0)
    def label(self,parent,text,size=11,color=None,bg=None,bold=False):
        return tk.Label(parent,text=text,fg=color or self.fg,bg=bg or self.panel,font=('Segoe UI',size,'bold' if bold else 'normal'),anchor='w',justify='left')
    def card(self,title):
        frame=tk.Frame(self.content,bg=self.panel,highlightbackground='#65704b',highlightthickness=1); frame.pack(fill='x',padx=18,pady=5)
        if title: self.label(frame,title,15,bold=True).pack(fill='x',padx=20,pady=(14,8))
        return frame
    def button(self,parent,text,cmd,primary=False,nav=False):
        from PIL import Image,ImageDraw,ImageTk
        import tkinter.font as tf
        font=tf.Font(family='Segoe UI',size=11,weight='bold')
        width=max(160 if nav else 105,font.measure(text)+36); height=43 if nav else 40
        c=tk.Canvas(parent,width=width,height=height,bg=parent.cget('bg'),highlightthickness=0,cursor='hand2',takefocus=1)
        c.selected=False; c.hover=False; c.down=False
        def paint(event=None):
            w=max(width,c.winfo_width()); h=height; scale=2
            active=primary or c.selected
            top,bottom=('#477d2e','#1b421c') if active else ('#34473b','#17251e')
            if c.hover: top,bottom=('#649d3c','#2b5a24') if active else ('#506451','#263b2c')
            if c.down: top,bottom=bottom,top
            im=Image.new('RGBA',(w*scale,h*scale)); d=ImageDraw.Draw(im)
            d.rounded_rectangle((2,5,w*2-2,h*2-1),radius=12,fill='#080e0b')
            mask=Image.new('L',im.size); md=ImageDraw.Draw(mask); md.rounded_rectangle((2,2,w*2-3,h*2-7),radius=11,fill=255)
            from PIL import ImageColor
            aa=ImageColor.getrgb(top); bb=ImageColor.getrgb(bottom); grad=Image.new('RGBA',im.size); gd=ImageDraw.Draw(grad)
            for y in range(h*2):
                t=y/(h*2-1); gd.line((0,y,w*2,y),fill=tuple(round(a+(b-a)*t) for a,b in zip(aa,bb))+(255,))
            im.paste(grad,(0,0),mask); d=ImageDraw.Draw(im)
            d.rounded_rectangle((2,2,w*2-3,h*2-7),radius=11,outline='#d0b96d' if c.hover or active else '#536b54',width=2)
            d.line((16,5,w*2-17,5),fill='#a3bb83' if active else '#657a66',width=1)
            c.pic=ImageTk.PhotoImage(im.resize((w,h),Image.Resampling.LANCZOS)); c.delete('all'); c.create_image(0,0,image=c.pic,anchor='nw'); c.create_text(16 if nav else w/2,h/2-2+(1 if c.down else 0),text=text,font=font,fill='#f3f7e9',anchor='w' if nav else 'center')
        def hover(v): c.hover=v; paint()
        def press(e): c.focus_set(); c.down=True; paint()
        def release(e):
            was=c.down; c.down=False; paint()
            if was and 0<=e.x<c.winfo_width() and 0<=e.y<c.winfo_height(): cmd()
        c.bind('<Configure>',paint); c.bind('<Enter>',lambda e:hover(True)); c.bind('<Leave>',lambda e:hover(False)); c.bind('<ButtonPress-1>',press); c.bind('<ButtonRelease-1>',release); c.bind('<Return>',lambda e:cmd()); c.bind('<space>',lambda e:cmd()); c.bind('<FocusIn>',lambda e:hover(True)); c.bind('<FocusOut>',lambda e:hover(False)); c.paint=paint
        return c
    def dark_title(self):
        if os.name=='nt':
            try:
                import ctypes
                hwnd=ctypes.windll.user32.GetParent(self.root.winfo_id())
                value=ctypes.c_int(1)
                ctypes.windll.dwmapi.DwmSetWindowAttribute(hwnd,20,ctypes.byref(value),4)
                # Windows 11 explicit caption and border colors (COLORREF).
                for attr,color in ((35,0x000000),(34,0x34453b),(36,0xe9eee9)):
                    val=ctypes.c_uint(color)
                    ctypes.windll.dwmapi.DwmSetWindowAttribute(hwnd,attr,ctypes.byref(val),4)
            except Exception: pass
    def settings_card(self):
        f=self.card('' if self.page=='Settings' else '⚙   System & Update Settings')
        grid=tk.Frame(f,bg=self.panel); grid.pack(fill='x',padx=18,pady=14)
        for i in range(2): grid.columnconfigure(i,weight=1,uniform='settings')
        entries=[('↻','Background updates','Keep addons up to date.',self.auto,self.persist),('▦','Start with Windows','Launch automatically.',self.start,self.startup),('▤','Automatic backups','Last 3 versions retained.',None,None),('✓','Update verification','Release checksums verified.',None,None)]
        for i,(icon,title,desc,var,cmd) in enumerate(entries):
            row=tk.Frame(grid,bg=self.panel,highlightbackground='#35423a',highlightthickness=1); row.grid(row=i//2,column=i%2,sticky='nsew',padx=4,pady=4)
            self.label(row,icon,22,self.green).pack(side='left',padx=10)
            info=tk.Frame(row,bg=self.panel); info.pack(side='left',fill='both',expand=True,pady=8)
            self.label(info,title,11,bold=True).pack(anchor='w'); self.label(info,desc,9,'#b7c4b8').pack(anchor='w')
            if var is None: self.label(row,'✓',15,self.green).pack(side='right',padx=8)
            else:
                from PIL import Image, ImageDraw, ImageTk
                toggle=tk.Label(row,bg=self.panel,bd=0,highlightthickness=0,cursor='hand2',takefocus=True); toggle.pack(side='right',padx=12)
                def paint(t=toggle,v=var):
                    scale=4; w,h=52,30
                    im=Image.new('RGB',(w*scale,h*scale),self.panel); d=ImageDraw.Draw(im)
                    def rr(box,r,fill,outline=None):
                        d.rounded_rectangle(tuple(int(x*scale) for x in box),radius=r*scale,fill=fill,outline=outline,width=scale)
                    on=v.get(); hover=getattr(t,'hover',False)
                    rr((2,5,50,28),11,'#0a100d')
                    rr((2,3,50,25),11,('#477b32' if hover else '#386629') if on else ('#46564e' if hover else '#303e37'),'#91b66d' if on else '#64766a')
                    rr((4,5,48,15),5,'#56863b' if on else '#43534a')
                    x=28 if on else 5
                    d.ellipse((x*scale,6*scale,(x+18)*scale,24*scale),fill='#18251a')
                    d.ellipse((x*scale,5*scale,(x+18)*scale,23*scale),fill='#e8eee2',outline='#b4c3ad',width=scale)
                    t.image=ImageTk.PhotoImage(im.resize((w,h),Image.Resampling.LANCZOS)); t.configure(image=t.image)
                def click(e,v=var,c=cmd,p=paint): v.set(not v.get()); c(); p()
                def hover(e,t=toggle,p=paint,state=True): t.hover=state; p()
                toggle.bind('<Button-1>',click); toggle.bind('<space>',click); toggle.bind('<Return>',click)
                toggle.bind('<Enter>',hover); toggle.bind('<Leave>',lambda e,f=hover:f(e,state=False)); paint()

    def show_page(self,page):
        self.page=page; self.labels={}; self.details={}; self.checked=None
        for w in self.content.winfo_children(): w.destroy()
        for n,b in self.nav.items(): b.selected=(n==page); b.paint()
        if page=='Dashboard':
            from PIL import Image,ImageTk
            hero=tk.Canvas(self.content,height=130,bg=self.bg,highlightthickness=0); hero.pack(fill='x',padx=18,pady=(12,4))
            original=Image.open(Path(__file__).parent/'hero.png')
            def resize(e):
                # keep the original composition, with no separate duplicated heading
                from PIL import ImageOps
                h=max(90,round(e.width*original.height/original.width)); hero.configure(height=h) if abs(e.height-h)>1 else None
                pic=ImageTk.PhotoImage(ImageOps.contain(original,(max(1,e.width),h),Image.Resampling.LANCZOS)); hero.image=pic; hero.delete('all'); hero.create_image(e.width//2,0,image=pic,anchor='n')
            hero.bind('<Configure>',resize)
        else:
            self.label(self.content,page,25,self.fg,self.bg,True).pack(anchor='w',padx=18,pady=12)
        if page in ('Dashboard','Updates'):
            f=tk.Frame(self.content,bg=self.panel,highlightbackground='#66705a',highlightthickness=1); f.pack(fill='x',padx=18,pady=5)
            self.checked=self.label(f,'Last checked: '+self.cfg.get('last_checked','Not yet recorded'),11,self.green); self.checked.pack(side='left',padx=16,pady=10)
            if page=='Dashboard': self.button(f,'↓  Update All',lambda:self.run(None),True).pack(side='right',padx=8,pady=5)
        if page in ('Dashboard','Updates','My Addons','Backups'):
            f=self.card('↻   Recent Updates' if page=='Dashboard' else '')
            names=managed_names(self.cfg)
            if not names: self.label(f,"No managed addons",12).pack(anchor="w",padx=22,pady=12)
            for n in reversed(names):
                row=tk.Frame(f,bg=self.panel); row.pack(fill='x',padx=22,pady=12)
                tk.Frame(row,bg='#7bdc32',width=3).pack(side='left',fill='y',padx=(0,12))
                self.art(row,self.addon_icon(n),48,48).pack(side='left',padx=(0,12))
                info=tk.Frame(row,bg=self.panel,width=180); info.pack(side='left',fill='none'); info.pack_propagate(False); info.configure(height=60); stack=tk.Frame(info,bg=self.panel); stack.place(relx=0,rely=.5,anchor='w'); self.label(stack,n,14,self.gold,bold=True).pack(anchor='w'); self.labels[n]=self.label(stack,'',11); self.labels[n].pack(anchor='w')
                if page=='My Addons': self.button(row,'Update',lambda n=n:self.run([n]),True).pack(side='right',padx=4)
                if page in ('Dashboard','Backups'): self.button(row,'Rollback',lambda n=n:self.rollback(n)).pack(side='right',padx=4)
                self.details[n]=self.label(row,self.cfg.get('updated',{}).get(n,'Update time not recorded'),10,'#aebdb1'); self.details[n].pack(side='right',padx=16)
                if page in ('Dashboard','My Addons','Updates','Backups'): self.bind_addon_menu(row,n)
        if page in ('Dashboard','Settings'): self.settings_card()
        if page=='Settings':
            f=self.card('SmartFarm market data')
            self.farm_label=self.label(f,self.farm.status,11); self.farm_label.pack(anchor='w',padx=16,pady=8)
            self.label(f,'US PvP Alliance | Blizzard house 110 | hourly refresh',10).pack(anchor='w',padx=16,pady=3)
            self.button(f,'Connect Blizzard',self.configure_farm,True).pack(anchor='w',padx=16,pady=4)
            self.button(f,'Character & professions',self.farm_profile).pack(anchor='w',padx=16,pady=4)
            self.button(f,'Refresh market now',lambda:self.refresh_farm(True)).pack(anchor='w',padx=16,pady=4)
            self.button(f,'Disconnect Blizzard',self.disconnect_farm).pack(anchor='w',padx=16,pady=4)
            h=self.card('SmartHub '+HUB_VERSION); self.button(h,'Check for launcher update',lambda:self.run(None)).pack(anchor='w',padx=16,pady=8)
            f=self.card('WoW AddOns folder'); ttk.Entry(f,textvariable=self.path).pack(fill='x',padx=16,pady=8); self.button(f,'Browse',self.browse).pack(anchor='w',padx=16,pady=8); self.button(f,'Save path',lambda:(self.persist(),self.refresh())).pack(anchor='w',padx=16,pady=8)
        if page=='Logs':
            f=self.card('Private error reporting')
            for title,cmd in [('Open local error logs',lambda:os.startfile(ROOT)),('Configure private error reporting',self.configure_reporting),('Send test report',self.test_report)]: self.button(f,title,cmd).pack(anchor='w',padx=16,pady=6)
        self.refresh(); self.canvas.yview_moveto(0)
    def bind_addon_menu(self,widget,name):
        widget.bind('<Button-3>',lambda e,n=name:self.addon_menu(e,n),add='+')
        for child in widget.winfo_children(): self.bind_addon_menu(child,name)
    def addon_menu(self,event,name):
        if getattr(self,'context_menu',None): self.context_menu.destroy()
        menu=self.context_menu=tk.Menu(self.root,tearoff=False,bg=self.panel,fg=self.fg,activebackground='#427b29',activeforeground=self.fg)
        menu.add_command(label='Uninstall addon…',command=lambda:self.uninstall(name),state='disabled' if self.busy else 'normal')
        try: menu.tk_popup(event.x_root,event.y_root)
        finally: menu.grab_release()
    def uninstall(self,name):
        if self.busy or (name=='SmartFarm' and self.farm.busy) or name not in managed_names(self.cfg): return
        self.busy=True
        try:
            if not messagebox.askyesno('Uninstall '+name,'Close WoW before continuing.\n\nPermanently remove '+name+' from SmartHub, its addon folder and all its version backups? Other addons will not be changed.',parent=self.root): return
            settings=messagebox.askyesnocancel('Saved settings','Also delete '+name+' SavedVariables (.lua and .lua.bak) for all accounts and characters?\n\nYes = delete settings. No = keep settings. Cancel = abort uninstall.',parent=self.root)
            if settings is None: return
            targets=uninstall_targets(Path(self.path.get()),name,settings)
            # Record exclusion before deleting: even a partial failure must not trigger reinstall.
            self.cfg['uninstalled']=sorted(set(self.cfg.get('uninstalled',[]))|{name})
            try: self.persist()
            except Exception:
                self.cfg['uninstalled'].remove(name); raise
            errors=[]
            for target in targets:
                try:
                    if target.is_dir(): shutil.rmtree(target)
                    elif target.exists(): target.unlink()
                except OSError as e: errors.append(str(e))
            self.cfg.get('updated',{}).pop(name,None); self.persist()
            self.show_page(self.page)
            if errors:
                self.status.config(text=name+' disabled; some files could not be removed')
                messagebox.showerror('Incomplete uninstall','\n'.join(errors),parent=self.root)
            else: self.status.config(text=name+' uninstalled')
        except Exception as e:
            logging.exception('Uninstall'); messagebox.showerror('Uninstall',str(e),parent=self.root)
        finally: self.busy=False
    def configure_farm(self):
        # Credentials are written only into the Windows vault, never settings.json.
        old=None
        try: old=farm_service.credentials()
        except Exception: pass
        client=simpledialog.askstring('SmartFarm','Blizzard Client ID',initialvalue=old[0] if old else '',parent=self.root)
        if not client or not client.strip(): return
        secret=simpledialog.askstring('SmartFarm','Blizzard Client Secret (stored in Windows Credential Manager)',show='*',parent=self.root)
        if not secret: return
        try: farm_service.store(client.strip(),secret.strip())
        except Exception:
            messagebox.showerror('SmartFarm','Could not save credentials securely in Windows Credential Manager. No plaintext credentials saved.',parent=self.root); return
        self.cfg.setdefault('farm_level',60); self.cfg.setdefault('farm_skills',['Skinning']); self.persist()
        self.farm.reset(); self.refresh_farm(True)
    def farm_profile(self):
        level=simpledialog.askinteger('SmartFarm','Character level',initialvalue=self.cfg.get('farm_level',60),minvalue=1,maxvalue=60,parent=self.root)
        if level is None: return
        skills=simpledialog.askstring('SmartFarm','Gathering professions (comma separated)',initialvalue=', '.join(self.cfg.get('farm_skills',['Skinning'])),parent=self.root)
        if skills is None: return
        self.cfg['farm_level']=level; self.cfg['farm_skills']=[x.strip().title() for x in skills.split(',') if x.strip()]; self.persist(); self.farm.reset(); self.refresh_farm(True)
    def disconnect_farm(self):
        if not messagebox.askyesno('SmartFarm','Remove saved Blizzard credentials and stop market refreshes?',parent=self.root): return
        try: farm_service.forget(); self.farm.reset(); self.farm.status='Not configured'; self.show_page(self.page)
        except Exception: messagebox.showerror('SmartFarm','Could not remove credentials from Windows Credential Manager.',parent=self.root)
    def refresh_farm(self,force=False):
        if self.busy or 'SmartFarm' not in managed_names(self.cfg): return
        self.farm.refresh(Path(self.path.get())/'SmartFarm',self.cfg.get('farm_level',60),self.cfg.get('farm_skills',['Skinning']),force)
        if self.page=='Settings' and hasattr(self,'farm_label') and self.farm_label.winfo_exists(): self.farm_label.config(text=self.farm.status)
    def configure_reporting(self):
        secret=simpledialog.askstring('Private reporting','Paste your GitHub token (stored in Windows Credential Manager):',show='*',parent=self.root)
        if not secret: return
        try:
            reporting.store(secret.strip()); self.status.config(text='Reporting token saved securely')
        except Exception: self.status.config(text='Could not save reporting token')
    def test_report(self):
        def work():
            try: self.q.put(('report','Test report created: #'+str(reporting.submit(reporting.token(),'SmartHub connectivity test','Test only. No local data included.'))))
            except Exception as e: self.q.put(('report',str(e)))
        threading.Thread(target=work,daemon=True).start()
    def persist(self): self.cfg.update(path=self.path.get(),auto=self.auto.get(),startup=self.start.get()); save(self.cfg)
    def browse(self):
        p=filedialog.askdirectory(initialdir=self.path.get());
        if p: self.path.set(p); self.persist(); self.refresh()
    def startup(self):
        import winreg
        try:
            with winreg.CreateKey(winreg.HKEY_CURRENT_USER,r'Software\Microsoft\Windows\CurrentVersion\Run') as k:
                if self.start.get(): winreg.SetValueEx(k,'SmartHub',0,winreg.REG_SZ,f'"{sys.executable}" "{Path(__file__).resolve()}" --tray')
                else:
                    try: winreg.DeleteValue(k,'SmartHub')
                    except FileNotFoundError: pass
            self.persist()
        except OSError as e: messagebox.showerror('Startup',str(e))
    def refresh(self):
        for n,l in self.labels.items(): l.config(text=version(Path(self.path.get()),n))
    def run(self,names):
        if self.busy: return
        requested=None if names is None else tuple(n for n in names if n in managed_names(self.cfg))
        if requested==(): return
        self.persist(); self.busy=True; folder=Path(self.path.get()); self.status.config(text='Checking releases…')
        def work():
            global NAMES
            try:
                manifest=json.loads(fetch(BASE+'manifest.json?refresh='+str(__import__('time').time_ns()))); results=[]
                discovered=catalog_names(manifest)
                for n in discovered:
                    try:
                        if hub_update.cache_icon(BASE,ROOT,n,manifest[n],fetch): self.q.put(('icons',''))
                    except Exception: logging.exception('Icon '+n)
                try:
                    pending=hub_update.prepare(BASE,ROOT,HUB_VERSION,fetch)
                except Exception:
                    logging.exception('Launcher update'); pending=None
                old=NAMES; NAMES=tuple(dict.fromkeys((*old,*discovered)))
                if NAMES!=old: self.q.put(('catalog',NAMES))
                selected=managed_names(self.cfg) if requested is None else requested
                for n in selected:
                    try: results.append(n+': '+(update(folder,n,manifest[n]) if n in manifest else 'No release published'))
                    except Exception as e: logging.exception(n); results.append(n+': '+str(e))
                self.q.put(('done','; '.join(results)))
                if pending: self.q.put(('hub_update',str(pending)))
            except Exception as e: logging.exception('Update'); self.q.put(('done',str(e)))
        threading.Thread(target=work,daemon=True).start()
    def rollback(self,n):
        if self.busy or n not in managed_names(self.cfg):return
        p=ROOT/'backups'/n; choices=sorted(p.iterdir(),reverse=True) if p.exists() else []
        if not choices: self.status.config(text='No backup available'); return
        win=tk.Toplevel(self.root); win.title('Rollback '+n)
        for b in choices:
            def restore(b=b):
                if self.busy or n not in managed_names(self.cfg): return
                try: replace(Path(self.path.get()),n,b); self.refresh(); self.auto.set(False); self.persist(); self.status.config(text='Rolled back; automatic updates paused'); win.destroy()
                except Exception as e: logging.exception('Rollback'); messagebox.showerror('Rollback',str(e))
            ttk.Button(win,text=b.name,command=restore).pack(fill='x',padx=10,pady=4)
    def report_pending(self):
        if self.reporting_busy: return
        self.reporting_busy=True; folder=Path(self.path.get()); names=managed_names(self.cfg)
        def work():
            try:
                count=reporting.send_pending(folder,ROOT/'sent-diagnostics.json',names)
                if count: self.q.put(('report',f'Diagnostic reports sent: {count}'))
            except Exception as e: logging.warning('Diagnostic delivery failed: %s',type(e).__name__); self.q.put(('report','Diagnostic delivery failed; see local logs'))
            finally: self.reporting_busy=False
        threading.Thread(target=work,daemon=True).start()
    def tick(self):
        self.refresh_farm()
        self.report_pending()
        if self.auto.get(): self.run(None)
        self.root.after(60000,self.tick)
    def poll(self):
        if getattr(self,'activation_event',None):
            if self.wait_activation(self.activation_event,0)==0:
                self.q.put(('show',''))
        while not self.q.empty():
            kind,msg=self.q.get()
            if kind=='done':
                from datetime import datetime
                stamp=datetime.now().strftime('%b %d, %I:%M %p'); self.cfg['last_checked']=stamp
                for n in NAMES:
                    if n+': Updated to ' in msg: self.cfg.setdefault('updated',{})[n]='Updated '+stamp
                self.persist(); self.busy=False; self.status.config(text=msg); self.refresh(); self.refresh_farm()
                if self.checked is not None: self.checked.config(text='Last checked: '+stamp)
                for n,l in self.details.items(): l.config(text=self.cfg.get('updated',{}).get(n,'Update time not recorded'))
            elif kind=='farm':
                if self.page=='Settings' and hasattr(self,'farm_label') and self.farm_label.winfo_exists(): self.farm_label.config(text=msg)
            elif kind=='icons':
                self.images.clear(); self.show_page(self.page)
            elif kind=='hub_update':
                try:
                    self.persist(); self.remember_window()
                    hub_update.launch(ROOT,Path(__file__).resolve().parent,Path(msg),self.root.state()=='withdrawn')
                    self.closing=True
                    if self.tray: self.tray.stop(); self.tray=None
                    self.root.destroy(); return
                except Exception: logging.exception('Launcher handoff'); self.status.config(text='Launcher update could not start; see logs')
            elif kind=='catalog':
                self.cfg['catalog']=list(msg); self.persist(); self.show_page(self.page)
            elif kind=='report': self.status.config(text=msg)
            elif kind=='show':
                if self.root.state() in ('withdrawn','iconic'):
                    self.root.deiconify(); self.restore_window()
                self.root.lift(); self.root.focus_force()
            elif kind=='quit':
                if self.busy:
                    self.status.config(text='An update is running; exit after it finishes'); continue
                self.closing=True; self.remember_window()
                if self.tray:
                    try: self.tray.stop()
                    except Exception: logging.exception('Tray shutdown')
                    self.tray=None
                self.root.destroy(); return
        self.root.after(250,self.poll)
    def hide(self):
        if self.closing or self.root.state()=='withdrawn': return
        self.remember_window()
        try:
            import pystray
            from PIL import Image,ImageDraw
            if not self.tray:
                im=Image.open(Path(__file__).parent/'SmartHub.ico').convert('RGBA'); self.tray=pystray.Icon('SmartHub',im,'SmartHub',pystray.Menu(pystray.MenuItem('Open',lambda:self.q.put(('show','')),default=True),pystray.MenuItem('Exit',lambda:self.q.put(('quit',''))))); self.tray.run_detached()
            self.root.withdraw()
        except Exception:
            logging.exception('Tray initialization'); self.tray=None; self.root.iconify()

def main():
    mutex=event=None
    if os.name=='nt':
        import ctypes
        from ctypes import wintypes
        k=ctypes.WinDLL('kernel32',use_last_error=True)
        k.CreateMutexW.argtypes=[ctypes.c_void_p,wintypes.BOOL,wintypes.LPCWSTR]; k.CreateMutexW.restype=wintypes.HANDLE
        k.CreateEventW.argtypes=[ctypes.c_void_p,wintypes.BOOL,wintypes.BOOL,wintypes.LPCWSTR]; k.CreateEventW.restype=wintypes.HANDLE
        k.SetEvent.argtypes=[wintypes.HANDLE]; k.CloseHandle.argtypes=[wintypes.HANDLE]
        k.WaitForSingleObject.argtypes=[wintypes.HANDLE,wintypes.DWORD]; k.WaitForSingleObject.restype=wintypes.DWORD
        # Create the event first so a simultaneous second launch can always signal it.
        event=k.CreateEventW(None,False,False,'Local\\SmartHub.Launcher.Activate')
        if not event: raise ctypes.WinError(ctypes.get_last_error())
        mutex=k.CreateMutexW(None,False,'Local\\SmartHub.Launcher.Instance')
        error=ctypes.get_last_error()
        if not mutex:
            k.CloseHandle(event); raise ctypes.WinError(error)
        if error==183:
            if '--tray' not in sys.argv: k.SetEvent(event)
            k.CloseHandle(mutex); k.CloseHandle(event); return
        ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID('SmartHub.Launcher')
    app=None
    try:
        app=App(); app.activation_event=event
        if event: app.wait_activation=k.WaitForSingleObject
        app.root.mainloop()
    finally:
        if app and app.tray:
            try: app.tray.stop()
            except Exception: logging.exception('Tray shutdown')
        if mutex: k.CloseHandle(mutex)
        if event: k.CloseHandle(event)

if __name__=='__main__': main()
