"""Starts the app in simulators on the asked screens and saves pictures: shots.py App.app outdir"""
import json, os, subprocess, sys, time
app, out = sys.argv[1], sys.argv[2]; B = "com.aries-rst.nardygame.app"; log = []
def sh(*a): return subprocess.run(a, capture_output=True, text=True)
rt = [r for r in json.loads(sh("xcrun", "simctl", "list", "runtimes", "-j").stdout)["runtimes"] if r["isAvailable"] and r["platform"] == "iOS"]
rt.sort(key=lambda r: [int(x) for x in r["version"].split(".")]); r = rt[-1]; types = r["supportedDeviceTypes"]
def pick(*names):
    for n in names:
        t = sorted((t for t in types if n in t["name"]), key=lambda t: t["name"])
        if t: return t[-1]
def run(tag, t, names):
    if not t: return log.append(tag + " no device")
    u = sh("xcrun", "simctl", "create", tag, t["identifier"], r["identifier"]).stdout.strip(); log.append(f"{tag} {t['name']} {r['name']}")
    sh("xcrun", "simctl", "boot", u); sh("xcrun", "simctl", "bootstatus", u, "-b")
    sh("xcrun", "simctl", "status_bar", u, "override", "--time", "9:41", "--batteryState", "charged", "--batteryLevel", "100", "--cellularBars", "4", "--wifiBars", "3")
    sh("xcrun", "simctl", "install", u, app)
    for n in names:
        sh("xcrun", "simctl", "terminate", u, B); sh("xcrun", "simctl", "launch", u, B, "-shot", n); p = f"{out}/{tag}_{n}.png"; t0 = time.time()
        while time.time() - t0 < 60:  # a slow machine shows the empty launch screen for a while
            time.sleep(2); sh("xcrun", "simctl", "io", u, "screenshot", "--type=png", p)
            if os.path.exists(p) and os.path.getsize(p) > 110000: break
        time.sleep(16 if "daily" in n else 12 if "premium" in n else 5); sh("xcrun", "simctl", "io", u, "screenshot", "--type=png", p); log.append(f"{n} {time.time() - t0:.0f}s {os.path.getsize(p)}")
        open(f"{out}/log.txt", "w").write("\n".join(log))
    sh("xcrun", "simctl", "shutdown", u)
S = ["home_{}", "long_{}_wood", "fevga_{}_khokhloma", "short_{}_tournament", "tavla_{}_mahogany", "plakoto_{}_iznik", "long_{}_samarkand", "themes_{}_samarkand", "daily_{}_suzani"]
L = ["short_{}_walnut_land", "long_{}_wood_land", "daily_{}_suzani_land"]
def both(x): return [a.format(l) for l in ("en", "ru") for a in x]
run("phone", pick("Pro Max"), both(S + L) + ["premium_ru_wood_land"])
run("small", pick("iPhone SE", "iPhone 17e", "iPhone 16e"), ["daily_ru_wood_land", "daily_ru_wood", "premium_ru_wood_land"])
run("ipad", pick("iPad Pro 13-inch", "iPad Pro (12.9"), both(S) + ["long_ru_wood_land"])
