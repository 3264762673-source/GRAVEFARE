class_name MatchCloseFiles
extends RefCounted

## The managed Linux Host and Godot share the kernel monotonic clock. This
## fixed helper supplies durable POSIX file operations absent from FileAccess.
## No credentials, executable game text or shell command is accepted.
const HELPER := """
import base64, json, os, stat, sys, time
def pairs(items):
    out = {}
    for k,v in items:
        if k in out: raise ValueError('duplicate field')
        out[k] = v
    return out
def number(v):
    x = int(v)
    if abs(x)>9007199254740991: raise ValueError('unsafe integer')
    return x
def bad(v): raise ValueError('noninteger number')
def checked(p):
    p = os.path.abspath(p)
    q = '/'
    for c in p.split('/')[1:]:
        q = os.path.join(q,c)
        if os.path.islink(q): raise ValueError('symlink component')
    return p
try:
    op = sys.argv[1]
    if op == 'clock': result = {'monotonic_ms':time.monotonic_ns()//1000000}
    elif op == 'parse': result = {'value':json.loads(base64.b64decode(sys.argv[2]).decode('utf-8'),object_pairs_hook=pairs,parse_int=number,parse_float=bad,parse_constant=bad)}
    elif op == 'read':
        p = checked(sys.argv[2]); fd = os.open(p,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
        with os.fdopen(fd,'rb') as f:
            s = os.fstat(f.fileno())
            if not stat.S_ISREG(s.st_mode) or stat.S_IMODE(s.st_mode)!=0o600 or s.st_uid!=os.getuid() or s.st_size>65536: raise ValueError('unsafe file')
            result = {'value':json.loads(f.read().decode('utf-8'),object_pairs_hook=pairs,parse_int=number,parse_float=bad,parse_constant=bad)}
    elif op == 'prepare':
        p = checked(sys.argv[2]); fd = os.open(p,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600); os.close(fd); result = {}
    elif op == 'commit':
        p,t = checked(sys.argv[2]),checked(sys.argv[3])
        if os.path.dirname(p)!=os.path.dirname(t): raise ValueError('different directory')
        fd = os.open(t,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
        with os.fdopen(fd,'rb') as f:
            s = os.fstat(f.fileno())
            if not stat.S_ISREG(s.st_mode) or stat.S_IMODE(s.st_mode)!=0o600 or s.st_uid!=os.getuid() or s.st_size>int(sys.argv[4]): raise ValueError('unsafe temporary')
            json.loads(f.read().decode('utf-8'),object_pairs_hook=pairs,parse_int=number,parse_float=bad,parse_constant=bad)
            os.fsync(f.fileno())
        os.replace(t,p)
        fd = os.open(os.path.dirname(p),os.O_RDONLY|os.O_DIRECTORY)
        try: os.fsync(fd)
        finally: os.close(fd)
        result = {}
    else: raise ValueError('unknown operation')
    print(json.dumps({'ok':True,**result},ensure_ascii=False,separators=(',',':')))
except Exception as e:
    print(json.dumps({'ok':False,'reason':type(e).__name__})); sys.exit(1)
"""

var python_executable: String = "python3"

func invoke(operation: String, args: PackedStringArray = []) -> Dictionary:
	var output: Array = []
	var command := PackedStringArray(["-c", HELPER, operation])
	if operation == "parse" and args.size() == 1:
		args = PackedStringArray([Marshalls.raw_to_base64(args[0].to_utf8_buffer())])
	command.append_array(args)
	var code := OS.execute(python_executable, command, output, false)
	var decoded: Variant = JSON.parse_string("".join(output))
	if code != 0 or not decoded is Dictionary or decoded.get("ok") != true:
		return {"ok": false}
	return decoded

func monotonic_ms() -> int:
	return int(invoke("clock").get("monotonic_ms", -1))

func read(path: String) -> Dictionary:
	return invoke("read", [path])

func write(path: String, document: Dictionary, limit: int = 65536) -> bool:
	# JSON.parse_string stores numbers as floats; write the frozen integer-only
	# wire form so parsed safe integers never become decimal/exponent tokens.
	var encoded: Variant = MatchCloseCanonical.encode(document)
	if not encoded is String: return false
	var raw: String = encoded
	if raw.to_utf8_buffer().size() > limit: return false
	var temporary := "%s.tmp.%s" % [path, Crypto.new().generate_random_bytes(12).hex_encode()]
	if not invoke("prepare", [temporary]).get("ok", false): return false
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		DirAccess.remove_absolute(temporary)
		return false
	file.store_string(raw)
	file.flush()
	file.close()
	var result := invoke("commit", [path, temporary, str(limit)])
	if not result.get("ok", false): DirAccess.remove_absolute(temporary)
	return result.get("ok", false)
