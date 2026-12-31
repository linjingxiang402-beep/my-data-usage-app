"""检查有没有个人信息。发现问题就让打包停下来。

  python3 tools/privacy_check.py source         检查仓库文件和提交记录
  python3 tools/privacy_check.py output 文件夹…  检查准备上传的安装包和截图

只报告在哪里、是哪一类，绝不把查到的内容写进记录，因为公开仓库的记录谁都能看。

仓库是私有的（环境变量 REPO_PRIVATE=true）时，提交作者的邮箱只提醒，不停止打包，
因为别人看不到。其他个人信息不管公开还是私有都会停止。
"""
import os
import re
import subprocess
import sys

PATTERNS = {
    "邮箱": rb"[A-Za-z0-9._%+-]+@(?:[A-Za-z0-9-]+\.)+(?:com|net|org|es|eu|cn|io|me|info|cat)\b",
    "手机号": rb"(?<![0-9A-Fa-f])(?:\+?34[ -]?)?[6789]\d{2}[ -]?(?:\d{3}[ -]?\d{3}|\d{2}[ -]\d{2}[ -]\d{2})(?![0-9A-Fa-f])",
    "NIE 或 DNI": rb"(?<![0-9A-Za-z])(?:[XYZxyz][ -]?\d{7}|\d{8})[ -]?[A-Za-z](?![0-9A-Za-z])",
    "登录凭证": rb"eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_\w{20,}",
    "证书或私钥": rb"-----BEGIN [A-Z ]*(?:PRIVATE KEY|CERTIFICATE)-----",
}
# 编译出来的程序里有大量随机字节，只查不会误报的几类。
BINARY_PATTERNS = ("邮箱", "登录凭证", "证书或私钥")
FORBIDDEN_FILES = re.compile(r"\.(p12|pfx|p8|cer|pem|key|mobileprovision|env)$|(^|/)\.env$", re.I)

# 测试里明显是编的值，以及不指向真人的邮箱。
FAKE = {b"600000000", b"600000001", b"34600000000", b"+34 600000000", b"600-000-000", b"600 00 00 00",
        b"60000000a", b"a@b.com", b"services.pepephone.com@evil.com"}
SAFE_EMAIL = re.compile(rb"@example\.com$|@users\.noreply\.github\.com$|^noreply@(?:anthropic|github)\.com$")

IS_PRIVATE = os.environ.get("REPO_PRIVATE") == "true"

problems = []
reminders = []


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True).stdout


def is_safe(value):
    return value in FAKE or SAFE_EMAIL.search(value) is not None


def scan(data, where, found=problems):
    kinds = BINARY_PATTERNS if b"\0" in data[:8192] else PATTERNS
    for kind in kinds:
        if any(not is_safe(m.group()) for m in re.finditer(PATTERNS[kind], data)):
            found.append(f"{where}：{kind}")


def check_source():
    names = set()
    for line in git("rev-list", "--objects", "--all").splitlines():
        sha, _, name = line.partition(b" ")
        if name and git("cat-file", "-t", sha.decode()).strip() == b"blob":
            name = name.decode()
            names.add(name)
            scan(git("cat-file", "blob", sha.decode()), f"文件 {name}（版本 {sha.decode()[:7]}）")
    for name in sorted(names):
        if FORBIDDEN_FILES.search(name):
            problems.append(f"文件 {name}：证书、密钥或密码文件不能放进仓库")
    for sha in git("rev-list", "--all").decode().split():
        scan(git("show", "-s", "--format=%an%n%ae%n%cn%n%ce", sha), f"提交 {sha[:7]} 的作者",
             reminders if IS_PRIVATE else problems)
        scan(git("show", "-s", "--format=%B", sha), f"提交 {sha[:7]} 的说明")


def check_output(folders):
    count = 0
    for folder in folders:
        for root, _, files in os.walk(folder):
            for name in files:
                path = os.path.join(root, name)
                count += 1
                if FORBIDDEN_FILES.search(name):
                    problems.append(f"{path}：里面有证书或描述文件")
                with open(path, "rb") as file:
                    scan(file.read(), path)
    if count == 0:
        problems.append("没有找到要检查的文件")


if sys.argv[1:] == ["source"]:
    check_source()
elif sys.argv[1:2] == ["output"] and sys.argv[2:]:
    check_output(sys.argv[2:])
else:
    sys.exit(__doc__)

for reminder in sorted(set(reminders)):
    print(f"::notice::仓库是私有的，先放行；公开之前要处理：{reminder}")
for problem in sorted(set(problems)):
    print(f"::error::发现个人信息：{problem}")
print("没有需要停止打包的问题。" if not problems else f"共 {len(set(problems))} 处，已停止。")
sys.exit(1 if problems else 0)
