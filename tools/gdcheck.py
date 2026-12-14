"""GDScript 粗查器：找「用到了但本文件没声明」的标识符。
gdlint 只查风格与语法，不查名字解析，这类错误它看不见。"""
import glob, io, re, sys

KEYWORDS = set("""if elif else for while return break continue pass var const func class extends
signal enum match when await yield is as in not and or true false null self preload load
static tool onready export setget remote master puppet func""".split())

BUILTIN = set("""print push_error push_warning print_rich str int float bool abs absf min max mini maxi
minf maxf clamp clampi clampf round roundi floor floori ceil ceili sqrt pow exp log sin cos tan
atan2 deg_to_rad rad_to_deg lerp lerpf sign signf snap snapped wrapf range len
is_instance_valid is_same typeof type_of var_to_str str_to_var hash weakref
Vector2 Vector2i Vector3 Vector3i Color Rect2 AABB Transform3D Basis Quaternion Plane
FileAccess JSON ResourceLoader DirAccess OS Time Input InputMap DisplayServer Callable
Node Node3D Node2D Control Mesh Array Dictionary String PackedStringArray
Config Services Events Settings GlobalParams GameTime InputRouter Engine MainLoop SceneTree
Tween TweenProperty RandomNumberGenerator Variant Object RefCounted Window AudioServer
ConfigFile InputEventKey InputEventMouseButton is_equal_approx roundf linearan_to_db
linear_to_db db_to_linear get_viewport get_window get_tree get_node""".split())

def strip_strings(src):
    src = re.sub(r'"""(?:.|\n)*?"""', '""', src)
    src = re.sub(r'"(?:\\.|[^"\\])*"', '""', src)
    src = re.sub(r"'(?:\\.|[^'\\])*'", "''", src)
    # 去掉行注释（# 到行尾），保留 ## 文档注释外的代码
    src = re.sub(r"#[^\n]*", "", src)
    return src

def check(path):
    raw = io.open(path, encoding="utf-8").read()
    src = strip_strings(raw)
    members = set(re.findall(r"^\s*(?:var|const|signal) ([A-Za-z_0-9]+)", src, re.M))
    funcs = set(re.findall(r"^\s*func ([A-Za-z_0-9]+)\(", src, re.M))
    known_global = members | funcs | BUILTIN | KEYWORDS

    out = []
    starts = [(m.start(), m.group(1), m.group(2))
              for m in re.finditer(r"^func ([A-Za-z_0-9]+)\(([^)]*)\)", src, re.M | re.S)]
    for i, (pos, name, argstr) in enumerate(starts):
        end = starts[i+1][0] if i+1 < len(starts) else len(src)
        body = src[pos:end]
        params = set(re.findall(r"([A-Za-z_0-9]+)\s*:", argstr))
        locals_ = set(re.findall(r"^\s*(?:var|const) ([A-Za-z_0-9]+)", body, re.M))
        locals_ |= set(re.findall(r"\bfor ([A-Za-z_0-9]+) in", body))
        known = known_global | params | locals_
        for m in re.finditer(r"(?<![\w\.\"'])([A-Za-z_][A-Za-z_0-9]*)\s*(?:\(|\.|\[)", body):
            ident = m.group(1)
            if ident in known:
                continue
            line = raw[:pos + m.start()].count("\n") + 1
            out.append((path, line, name, ident))
    return out

if __name__ == "__main__":
    targets = sys.argv[1:] or [p for p in glob.glob("**/*.gd", recursive=True)
                               if not p.startswith("addons/")]
    total = 0
    for p in sorted(targets):
        for item in check(p):
            print(f"{item[0]}:{item[1]}  in {item[2]}()  -> 未声明标识符: {item[3]}")
            total += 1
    print("可疑总数:", total)

# 用法：python3 tools/gdcheck.py [文件...]
# 不带参数时扫描全库（排除 addons）。
# 已知局限：不认继承来的方法（子类调父类方法会误报）、不解析 lambda 参数；
#          BUILTIN 表不全时会误报 Godot 内置类。看到可疑项要人工过一遍再动手。
# 存在意义：gdlint 只查风格与语法，**不查名字解析**，像 `L` / `WUXING` 这种
#         「改名漏网」导致的 Identifier not declared，只有这个检查器能提前抓到。
