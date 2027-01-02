# BAEKCo: 리눅스 서버의 데스크탑을 SSH 안으로 보여 준다. 설치도, 열린 포트도, 관리자 권한도 필요 없다.
#  내 계정으로 이미 떠 있는 X 화면이 있으면 그것을, 없으면 가상 화면(Xvfb)을 하나 띄워 쓴다. 연결이 끊겨도 데스크탑은 남는다.
#  나가는 것: 길이(4) + 종류(1) + 내용.  S 크기(JSON)  F 바뀐 곳(x,y,w,h 각 2바이트 + JPEG)  C 커서(x,y)  E 오류
#  들어오는 것: 한 줄에 하나.  a 받음 / m x y / d 버튼 / u 버튼 / w dx dy / k 키심 1|0 / t 글(JSON) / full / stop
import ctypes as C, ctypes.util, io, json, os, shutil, signal, struct, subprocess, sys, threading, time
HOME = os.path.expanduser('~'); DIR = HOME + '/.cache/baekco'; STATE = DIR + '/desk.json'
out = sys.stdout.buffer; lock = threading.Lock()
def send(t, d=b''):
    with lock:
        out.write(struct.pack('>I', len(d) + 1) + t + d); out.flush()
def fail(s): send(b'E', s.encode()); sys.exit(1)
def session():
    for s in ('xfce4-session', 'mate-session', 'lxqt-session', 'startlxde', 'openbox-session'):
        if shutil.which(s): return s
if len(sys.argv) > 1 and sys.argv[1] == 'probe':
    def sh(c):
        try: return subprocess.run(c, shell=True, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, universal_newlines=True, timeout=6).stdout.strip()
        except Exception: return ''
    pil = True
    try: import PIL.Image
    except Exception: pil = False
    n = lambda s: int(float(s)) if s.replace('.', '', 1).isdigit() else 0
    raw = sh('nvidia-smi --query-gpu=index,uuid,name,utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits'); note = ''
    g = [dict(i=n(a[0]), id=a[1], name=a[2], use=n(a[3]), mem=n(a[4]), total=n(a[5]), temp=n(a[6]), who=[]) for a in (l.split(', ') for l in raw.splitlines()) if len(a) == 7]
    if g:                                                      # 누가 쓰는지
        by = {x['id']: x for x in g}
        for l in sh('nvidia-smi --query-compute-apps=gpu_uuid,pid --format=csv,noheader').splitlines():
            a = l.split(', ')
            try:
                import pwd; u = pwd.getpwuid(os.stat('/proc/' + a[1]).st_uid).pw_name; w = by[a[0]]['who']
                if u != 'root' and u not in w and len(w) < 4: w.append(u)      # root 는 대개 도커라 누구인지 모른다
            except (OSError, KeyError, IndexError): pass
    else:                                                      # 드라이버만 바뀌고 재부팅하지 않은 서버는 이름만 안다
        import glob
        for p in sorted(glob.glob('/proc/driver/nvidia/gpus/*/information')):
            try: g.append(dict(i=len(g), name=next(l for l in open(p) if l.startswith('Model')).split(':', 1)[1].strip()))
            except (OSError, StopIteration): pass
        if g: note = 'reboot' if 'mismatch' in sh('nvidia-smi 2>&1') else 'driver'
    for x in g: x.pop('id', None); x['name'] = x['name'].replace('NVIDIA ', '').replace('GeForce ', '')
    m = dict(l.split(':', 1) for l in open('/proc/meminfo')) if os.path.exists('/proc/meminfo') else {}
    kb = lambda k: int(m.get(k, '0').split()[0]) // 1024
    print(json.dumps(dict(host=os.uname().nodename, gui=bool(session() and shutil.which('Xvfb') and shutil.which('xauth') and pil and ctypes.util.find_library('Xtst')), tmux=bool(shutil.which('tmux')),
        gpus=g, note=note, load=os.getloadavg()[0], cpus=os.cpu_count(), ram=kb('MemTotal'), ramUsed=kb('MemTotal') - kb('MemAvailable')))); sys.exit()

from PIL import Image, ImageChops
X = C.CDLL(ctypes.util.find_library('X11') or 'libX11.so.6'); T = C.CDLL(ctypes.util.find_library('Xtst') or 'libXtst.so.6')
P, I, U, L = C.c_void_p, C.c_int, C.c_uint, C.c_ulong
class XImage(C.Structure): _fields_ = [('width', I), ('height', I), ('xoffset', I), ('format', I), ('data', P), ('byte_order', I), ('bitmap_unit', I), ('bitmap_bit_order', I), ('bitmap_pad', I), ('depth', I), ('bytes_per_line', I), ('bits_per_pixel', I)]
for f, r, a in ((X.XOpenDisplay, P, [C.c_char_p]), (X.XDefaultRootWindow, L, [P]), (X.XDisplayWidth, I, [P, I]), (X.XDisplayHeight, I, [P, I]),
                (X.XGetImage, C.POINTER(XImage), [P, L, I, I, U, U, L, I]), (X.XDestroyImage, I, [C.POINTER(XImage)]),
                (X.XSync, I, [P, I]), (X.XFlush, I, [P]), (X.XKeysymToKeycode, C.c_ubyte, [P, L]), (X.XkbKeycodeToKeysym, L, [P, C.c_ubyte, U, U]),
                (X.XChangeKeyboardMapping, I, [P, I, I, C.POINTER(L), I]), (X.XQueryPointer, I, [P, L, C.POINTER(L), C.POINTER(L)] + [C.POINTER(I)] * 4 + [C.POINTER(U)]),
                (T.XTestFakeMotionEvent, I, [P, I, I, I, L]), (T.XTestFakeButtonEvent, I, [P, U, I, L]), (T.XTestFakeKeyEvent, I, [P, U, I, L]),
                (T.XTestQueryExtension, I, [P] + [C.POINTER(I)] * 4)):
    f.restype = r; f.argtypes = a
EH = C.CFUNCTYPE(I, P, P); quiet = EH(lambda d, e: 0); X.XInitThreads(); X.XSetErrorHandler(quiet)

def attach(name, auth):
    if auth: os.environ['XAUTHORITY'] = auth
    else: os.environ.pop('XAUTHORITY', None)
    return X.XOpenDisplay(name.encode())
def mine():
    """내가 띄운 X 화면들 (실행 중인 X 서버만)"""
    for p in filter(str.isdigit, os.listdir('/proc')):
        try:
            if os.stat('/proc/' + p).st_uid != os.getuid(): continue
            a = open('/proc/%s/cmdline' % p).read().split('\0')
        except OSError: continue
        if os.path.basename(a[0]) not in ('Xvfb', 'Xorg', 'Xvnc', 'Xtigervnc'): continue
        d = next((s for s in a[1:] if s[:1] == ':' and s[1:].isdigit()), None)
        if d: yield d, (a[a.index('-auth') + 1] if '-auth' in a else None), int(p)
def start(w, h):
    s = session()
    if not s or not shutil.which('Xvfb'): fail('no desktop')
    os.makedirs(DIR, mode=0o700, exist_ok=True); auth = DIR + '/xauth'
    n = next(i for i in range(90, 300) if not os.path.exists('/tmp/.X11-unix/X%d' % i) and not os.path.exists('/tmp/.X%d-lock' % i)); d = ':%d' % n
    open(auth, 'a').close(); os.chmod(auth, 0o600)
    subprocess.run(['xauth', '-f', auth, 'add', d, '.', os.urandom(16).hex()], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    log = open(DIR + '/desk.log', 'w'); o = dict(stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True)
    x = subprocess.Popen(['Xvfb', d, '-screen', '0', '%dx%dx24' % (w, h), '-auth', auth, '-nolisten', 'tcp', '-noreset'], **o)
    e = dict(os.environ, DISPLAY=d, XAUTHORITY=auth, XDG_SESSION_TYPE='x11', GDK_BACKEND='x11', QT_QPA_PLATFORM='xcb', LIBGL_ALWAYS_SOFTWARE='1')
    if s.startswith('xfce'): e['XDG_CURRENT_DESKTOP'] = 'XFCE'
    for k in ('WAYLAND_DISPLAY', 'SSH_CONNECTION', 'SSH_CLIENT', 'SSH_TTY', 'SESSION_MANAGER'): e.pop(k, None)
    dpy = None
    for _ in range(60):
        dpy = attach(d, auth)
        if dpy: break
        time.sleep(.05)
    if not dpy: fail('no display')
    c = subprocess.Popen((['dbus-run-session', '--'] if shutil.which('dbus-run-session') else []) + [s], env=e, cwd=HOME, **o)
    json.dump(dict(display=d, x=x.pid, session=c.pid), open(STATE, 'w')); return dpy, True
def stop():
    try: s = json.load(open(STATE))
    except Exception: return
    ours = {p: d for d, _, p in mine()}
    if ours.get(s['x']) == s['display']:                       # 우리가 띄운 것이 맞을 때만
        for p in (s['session'], s['x']):
            try: os.killpg(p, signal.SIGTERM)
            except OSError: pass
    os.remove(STATE)
if len(sys.argv) > 1 and sys.argv[1] == 'stop': stop(); sys.exit()
W, H = (int(v) for v in (sys.argv[1:3] if len(sys.argv) > 2 else (1440, 900)))
dpy, fresh = None, False
for d, a, _ in mine():
    dpy = attach(d, a)
    if dpy: break
if not dpy: dpy, fresh = start(W, H)
root = X.XDefaultRootWindow(dpy); w, h = X.XDisplayWidth(dpy, 0), X.XDisplayHeight(dpy, 0)
z = [I() for _ in range(4)]
if not T.XTestQueryExtension(dpy, *map(C.byref, z)): fail('no xtest')
send(b'S', json.dumps(dict(w=w, h=h, fresh=fresh, host=os.uname().nodename)).encode())

inflight = 0; whole = True; wake = threading.Event(); XL = threading.Lock(); held = set(); spare = None
def key(code, down): T.XTestFakeKeyEvent(dpy, code, down, 0)
def strike(sym, down=None):
    """키심 하나. 자판에 없는 글자는 빈 키에 잠깐 얹어서 친다"""
    global spare
    code = X.XKeysymToKeycode(dpy, sym); shift = False
    if not code:
        if spare is None: spare = next((k for k in range(255, 8, -1) if not any(X.XkbKeycodeToKeysym(dpy, k, 0, l) for l in (0, 1))), 255)
        X.XChangeKeyboardMapping(dpy, spare, 2, (L * 2)(sym, sym), 1); X.XSync(dpy, 0); time.sleep(.02); code = spare
    elif X.XkbKeycodeToKeysym(dpy, code, 0, 0) != sym and X.XkbKeycodeToKeysym(dpy, code, 0, 1) == sym: shift = True
    if down is not None: key(code, down); return
    s = X.XKeysymToKeycode(dpy, 0xffe1)
    if shift: key(s, 1)
    key(code, 1); key(code, 0)
    if shift: key(s, 0)
    if code == spare: X.XSync(dpy, 0); time.sleep(.02)
def keysym(c): o = ord(c); return 0xff0d if c == '\n' else 0xff09 if c == '\t' else o if 32 <= o < 256 else 0x1000000 | o
def reader():
    global inflight, whole
    rest = [0.0, 0.0]
    for l in sys.stdin:
        a = l.split(None, 1); q = a[0] if a else ''
        try:
            if q == 'a': inflight = max(0, inflight - 1); wake.set(); continue
            if q == 'full': whole = True; inflight = 0; wake.set(); continue
            if q == 'stop': stop(); os._exit(0)
            v = a[1].split() if len(a) > 1 and q != 't' else []
            with XL:
                if q == 'm': T.XTestFakeMotionEvent(dpy, 0, max(0, min(w - 1, int(float(v[0])))), max(0, min(h - 1, int(float(v[1])))), 0)
                elif q in ('d', 'u'):
                    b = int(v[0]); (held.add if q == 'd' else held.discard)(b); T.XTestFakeButtonEvent(dpy, b, int(q == 'd'), 0)
                elif q == 'w':
                    for i, (neg, pos2) in enumerate(((6, 7), (4, 5))):
                        rest[i] += float(v[i]); n = min(12, int(abs(rest[i]) // 40)); b = pos2 if rest[i] > 0 else neg
                        for _ in range(n): T.XTestFakeButtonEvent(dpy, b, 1, 0); T.XTestFakeButtonEvent(dpy, b, 0, 0)
                        rest[i] = (abs(rest[i]) % 40) * (1 if rest[i] > 0 else -1)
                elif q == 'k': strike(int(v[0]), int(v[1]))
                elif q == 't':
                    for c in json.loads(a[1]): strike(keysym(c))
                X.XFlush(dpy)
            wake.set()
        except (ValueError, IndexError): pass
    with XL:                                                   # 끊기면 누르고 있던 버튼을 놓는다
        for b in held: T.XTestFakeButtonEvent(dpy, b, 0, 0)
        X.XSync(dpy, 0)
    os._exit(0)
threading.Thread(target=reader, daemon=True).start()
last = None; pos = None; idle = 0
while True:
    t0 = time.time(); im = None
    with XL:
        r, c2, x, y, a, b, m = L(), L(), I(), I(), I(), I(), U()
        X.XQueryPointer(dpy, root, *map(C.byref, (r, c2, x, y, a, b, m)))
        if inflight < 2: im = X.XGetImage(dpy, root, 0, 0, w, h, 0xffffffff, 2)
    if (x.value, y.value) != pos: pos = (x.value, y.value); send(b'C', struct.pack('>HH', *pos)); idle = 0
    if im:
        stride = im.contents.bytes_per_line; raw = C.string_at(im.contents.data, stride * h); X.XDestroyImage(im)
        box = None
        if whole or last is None or raw != last[1]:
            pic = Image.frombuffer('RGB', (w, h), raw, 'raw', 'BGRX', stride, 1)
            if whole or last is None: box = (0, 0, w, h); whole = False
            else: box = ImageChops.difference(pic, last[0]).getbbox()
            last = (pic, raw)
        if box:
            f = io.BytesIO(); big = (box[2] - box[0]) * (box[3] - box[1]) > w * h // 3
            pic.crop(box).save(f, 'JPEG', quality=74 if big else 86, subsampling=2 if big else 0)
            inflight += 1; idle = 0; send(b'F', struct.pack('>HHHH', box[0], box[1], box[2] - box[0], box[3] - box[1]) + f.getvalue())
        else: idle += 1
    wake.wait(max(.005, (.033 if idle < 60 else .12) - (time.time() - t0))); wake.clear()
