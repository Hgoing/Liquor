# Fetches Intel (x86_64) Homebrew bottles for the engine's third-party libraries into engine/deps/x86_64,
# then rewrites Homebrew placeholders and install names so the tree works from any path.
import json, os, subprocess, sys, tarfile, urllib.request, shutil, glob
ROOT = os.path.dirname(os.path.abspath(__file__))
DL, PFX = f"{ROOT}/deps/dl", f"{ROOT}/deps/x86_64"
TAGS = ["sequoia", "sonoma", "ventura", "monterey", "all"]
want = sys.argv[1:] or ["freetype", "gnutls", "molten-vk", "sdl2"]
seen, order = set(), []
def info(n): return json.load(urllib.request.urlopen(f"https://formulae.brew.sh/api/formula/{n}.json"))
def walk(n):
    if n in seen: return
    seen.add(n); j = info(n)
    for d in j.get("dependencies", []): walk(d)
    order.append(j)
for n in want: walk(n)
os.makedirs(DL, exist_ok=True); shutil.rmtree(PFX, ignore_errors=True); os.makedirs(PFX)
for j in order:
    files = j["bottle"]["stable"]["files"]; tag = next((t for t in TAGS if t in files), None)
    if not tag: print("no intel bottle:", j["name"]); continue
    f = files[tag]; out = f"{DL}/{j['name']}-{tag}.tar.gz"
    if not os.path.exists(out):
        req = urllib.request.Request(f["url"], headers={"Authorization": "Bearer QQ=="})
        open(out, "wb").write(urllib.request.urlopen(req).read())
    with tarfile.open(out) as t:
        top = t.getnames()[0].split("/")[0] + "/" + t.getnames()[0].split("/")[1] if "/" in t.getnames()[0] else None
        t.extractall(f"{DL}/x")
    keg = glob.glob(f"{DL}/x/{j['name']}/*")[0]
    for sub in ("lib", "include", "share/pkgconfig", "bin"):
        if os.path.isdir(f"{keg}/{sub}"):
            shutil.copytree(f"{keg}/{sub}", f"{PFX}/{sub}", dirs_exist_ok=True, symlinks=True)
    shutil.rmtree(f"{DL}/x"); print("ok", j["name"], tag)
# placeholders in pkg-config files
for pc in glob.glob(f"{PFX}/lib/pkgconfig/*.pc") + glob.glob(f"{PFX}/share/pkgconfig/*.pc"):
    s = open(pc).read()
    for ph in ("@@HOMEBREW_PREFIX@@", "@@HOMEBREW_CELLAR@@"): s = s.replace(ph, PFX)
    import re; s = re.sub(r"^prefix=.*$", f"prefix={PFX}", s, flags=re.M)
    s = re.sub(re.escape(PFX) + r"/[^/\s]+/[^/\s]+(/(lib|include))", PFX + r"\1", s)  # cellar/<name>/<ver>/lib -> lib
    open(pc, "w").write(s)
# install names: everything @rpath/<file>, rpath = @loader_path
for lib in glob.glob(f"{PFX}/lib/*.dylib"):
    if os.path.islink(lib): continue
    os.chmod(lib, 0o755)
    subprocess.run(["install_name_tool", "-id", "@rpath/" + os.path.basename(lib), lib], stderr=subprocess.DEVNULL)
    deps = subprocess.run(["otool", "-L", lib], capture_output=True, text=True).stdout.split("\n")[1:]
    for d in deps:
        d = d.strip().split(" ")[0]
        if d.startswith("@@HOMEBREW") or d.startswith("/usr/local") or d.startswith("/opt/homebrew"):
            subprocess.run(["install_name_tool", "-change", d, "@rpath/" + os.path.basename(d), lib], stderr=subprocess.DEVNULL)
    subprocess.run(["install_name_tool", "-add_rpath", "@loader_path", lib], stderr=subprocess.DEVNULL)
    subprocess.run(["codesign", "-s", "-", "-f", lib], stderr=subprocess.DEVNULL)
print("done", PFX)
