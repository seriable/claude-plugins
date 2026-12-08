"""Verify and finish a merge under the workflow's existing locks."""
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import socket
import subprocess
import sys
import time
from typing import NamedTuple
import uuid

import state


VERIFY_USAGE = "用法：merge-verify.sh [--wait <秒>] <branch> | --resume [<branch>]"
FINISH_USAGE = '用法：merge-finish.sh commit "<消息>" [<branch>] [--approve-rerun "<证据和决定>"] | abort [<branch>]'
JOURNAL_FIELDS = ("branch", "main_branch", "main", "worktree", "stage", "log",
                  "target", "tree", "finish", "prior_phase")
STEP_FIELDS = ("install_exit", "typecheck_exit", "format_exit")
BASH_SPACE = " \t\n\r\v\f"
UNICODE_SPACE = "\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2008\u2009\u200a\u2028\u2029\u205f\u3000"


class VerifyArgs(NamedTuple):
    branch: str
    resume: bool
    wait: float


class FinishArgs(NamedTuple):
    action: str
    message: str
    branch: str
    approval: str


def parse_verify(arguments):
    args = iter(arguments)
    branch, resume, wait = "", False, 0.0
    for arg in args:
        if arg == "--wait":
            seconds = next(args, "")
            if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", seconds):
                raise ValueError(VERIFY_USAGE)
            wait = float(seconds)
        elif arg == "--resume" and not resume:
            resume = True
        elif not branch and arg and not arg.startswith("-"):
            branch = arg
        else:
            raise ValueError(VERIFY_USAGE)
    if not (branch or resume):
        raise ValueError(VERIFY_USAGE)
    return VerifyArgs(branch, resume, wait)


def has_approval(text):
    # Bash's [[:space:]] uses the active locale and excludes NEL.
    locale = os.environ.get("LC_ALL") or os.environ.get("LC_CTYPE") or os.environ.get("LANG", "C")
    spaces = BASH_SPACE
    if locale not in ("C", "POSIX"):
        spaces += UNICODE_SPACE
        if os.name == "nt":
            spaces += "\u00a0\u2007\u202f"
    return bool(text.strip(spaces))


def parse_finish(arguments):
    args = iter(arguments)
    action = next(args, "")
    message = next(args, "") if action == "commit" else ""
    if action != "abort" and (action != "commit" or not message):
        raise ValueError(FINISH_USAGE)
    branch, approval = "", ""
    for arg in args:
        if arg == "--branch" and not branch:
            branch = next(args, "")
            if not branch or branch.startswith("-"):
                raise ValueError(FINISH_USAGE)
        elif arg == "--approve-rerun" and action == "commit" and not approval:
            approval = next(args, "")
            if not has_approval(approval):
                raise ValueError(FINISH_USAGE)
        elif not branch and arg and not arg.startswith("-"):
            branch = arg
        else:
            raise ValueError(FINISH_USAGE)
    return FinishArgs(action, message, branch, approval)


def count_failures(output, code):
    if code == 0:
        return 0
    output = re.sub(r"\x1b\[[0-9;]*m", "", output)
    js = re.findall(r"(?m)^\s*Tests:\s+([^\n]+)|^\s*Tests\s+([0-9][^\n]+)", output)
    pytest = re.findall(r"(?m)^=+[^\n]*?\b(\d+) failed\b[^\n]*=+\s*$", output)
    cargo = re.findall(r"(?m)^test result: [^\n]*?\b(\d+) failed\b", output)
    go = re.findall(r"(?m)^\s*--- FAIL: ", output)
    js_failures = [int(n) for group in js for n in re.findall(r"\b(\d+) failed\b", "".join(group))]
    return max(sum(js_failures), sum(map(int, pytest)), sum(map(int, cargo)), len(go)) or "unknown"


def summary(**fields):
    escapes = str.maketrans({"%": "%25", " ": "%20", "\n": "%0A", "\r": "%0D", "\t": "%09"})
    print(" ".join(f"{key}={value}".translate(escapes) for key, value in fields.items()), flush=True)


def shell_quote(value):
    """Quote a ref as Bash printf %q does in the command guidance."""
    if not value:
        return "''"
    if not value.isprintable():
        escaped = {"\n": r"\n", "\r": r"\r", "\t": r"\t", "\a": r"\a",
                   "\b": r"\b", "\v": r"\v", "\f": r"\f", "\x1b": r"\E",
                   "'": r"\'", "\\": r"\\"}
        return "$'" + "".join(escaped.get(c, c if c.isprintable() else
                                             f"\\{ord(c):03o}") for c in value) + "'"
    special = " \"'\\`$&;|<>()[]{}*?!,^"
    return "".join("\\" + c if c in special or (i == 0 and c in "#~") else c
                   for i, c in enumerate(value))


class MergeError(Exception):
    def __init__(self, message="", code=1):
        super().__init__(message)
        self.code = code


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


class Journal:
    def __init__(self, path):
        self.path = path
        self.record = {}

    def owner(self, local=False):
        owner = read_json(self.path.with_name("owner.json"))
        if local and (not owner.get("persistent") or owner.get("host") != socket.gethostname()):
            raise MergeError("无法确认本机持有该合入事务")
        return owner

    def holder(self):
        try:
            return read_json(self.path) if self.path.is_file() else self.owner()
        except (OSError, ValueError):
            return {}

    def load(self):
        if not self.path.is_file():
            raise MergeError("没有可恢复的合入事务")
        try:
            self.record = read_json(self.path)
            self.owner(local=True)
            for field in JOURNAL_FIELDS:
                self.record[field]
        except (OSError, KeyError, ValueError, TypeError, MergeError) as error:
            print(error, file=sys.stderr, flush=True)
            raise MergeError("无法读取合入事务记录")

    def write(self):
        tmp = self.path.with_name(".transaction.tmp")
        tmp.write_text(json.dumps(self.record, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        tmp.replace(self.path)

    def recover(self, record):
        if self.path.exists() or self.owner(local=True).get("branch") != record["branch"]:
            raise MergeError("无法确认中断事务的分支")
        self.record = record
        self.write()

    def update(self, **fields):
        self.record.update(fields)
        self.write()

    def reset(self, tree):
        for key in list(self.record):
            if key.endswith(("_exit", "_failures", "_record")):
                del self.record[key]
        self.update(tree=tree, active_step="")


class Merge:
    def __init__(self, repo, runs, locks, bash):
        self.repo = Path(repo)
        self.runs = Path(runs)
        self.runs_path = runs
        self.bash = Path(bash)
        self.scripts = Path(__file__).resolve().parent
        digest = hashlib.sha256(os.path.normcase(os.path.realpath(repo)).encode()).hexdigest()[:24]
        self.lock = "merge-" + digest
        self.operation = self.lock + "-operation"
        self.lock_dir = Path(locks) / self.lock
        self.journal = Journal(self.lock_dir / "transaction.json")
        self.identity = []
        if os.environ["CL_GIT_ID_EMAIL"]:
            self.identity = ["-c", f"user.name={os.environ['CL_GIT_ID_NAME']}",
                             "-c", f"user.email={os.environ['CL_GIT_ID_EMAIL']}"]
        self.branch = ""
        self.stage = ""
        self.candidate_tree = ""
        self.blocked = self.needs_delta_review = self.merge_differs = 0
        self.rerun_approval = "none"
        self.first_failures = self.rerun_failures = "skipped"

    @property
    def record(self):
        return self.journal.record

    @property
    def log(self):
        return self.native_path(self.record["log"])

    def run(self, command, check=False, **kwargs):
        result = subprocess.run([str(arg) for arg in command], cwd=str(self.repo), **kwargs)
        if check and result.returncode:
            raise MergeError(code=self.status(result))
        return result

    @staticmethod
    def status(result):
        code = result.returncode
        return 128 - code if code < 0 else code

    def git(self, *args, worktree=None, identity=False, **kwargs):
        command = ["git"]
        if worktree is not None:
            command.extend(("-C", worktree))
        if identity:
            command.extend(self.identity)
        return self.run([*command, *args], **kwargs)

    def git_text(self, *args, check=True, **kwargs):
        return self.git(*args, check=check, stdout=subprocess.PIPE,
                        **kwargs).stdout.decode("utf-8", "surrogateescape").rstrip("\n")

    def lock_command(self, *args, **kwargs):
        return self.run([self.bash, self.scripts / "lock.sh", *args], **kwargs)

    def cygpath(self, option, value):
        return self.run([self.bash.with_name("cygpath.exe"), option, "--", value], check=True,
                        stdout=subprocess.PIPE).stdout.decode("utf-8").rstrip("\n")

    def native_path(self, value):
        # Earlier Windows journals may contain Git Bash paths.
        if os.name == "nt" and value.startswith("/"):
            value = self.cygpath("-am", value)
        return Path(value)

    def merge_head(self):
        return self.git_text("rev-parse", "--verify", "-q", "MERGE_HEAD", check=False)

    def match_main(self):
        return (self.git_text("symbolic-ref", "--quiet", "--short", "HEAD", check=False)
                == self.record["main_branch"] and self.git_text("rev-parse", "HEAD") == self.record["main"])

    def match_pending(self):
        return self.match_main() and self.merge_head() == self.record["target"]

    def require_auto_tree(self):
        tree = self.record.get("auto_tree")
        if (not isinstance(tree, str) or not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", tree)
                or self.git_text("cat-file", "-t", tree, check=False, stderr=subprocess.DEVNULL) != "tree"):
            branch = shell_quote(self.branch)
            raise MergeError("缺少原始自动合并树或其对象无效，无法验证当前合入事务。"
                             f"请先运行 merge-finish.sh abort {branch}，再运行 merge-verify.sh {branch} 重新验证。")

    def observe(self, source):
        options = ["--unmerged"]
        if source == "resume" and not self.record.get("observed_merge"):
            options.append("--resolve-undo")
        data = self.git("ls-files", "-z", *options, check=True, stdout=subprocess.PIPE).stdout
        paths = {entry.split(b"\t", 1)[1].decode("utf-8", "backslashreplace")
                 for entry in data.split(b"\0") if entry}
        if source == "clean" and not self.record.get("observed_merge"):
            self.record["auto_tree"] = self.git_text("write-tree")
        self.journal.update(conflicts=sorted(paths.union(self.record.get("conflicts", []))),
                            observed_merge=True)
        return bool(paths)

    def conflict_guidance(self):
        branch, main = shell_quote(self.branch), shell_quote(self.record["main_branch"])
        print(f"请先运行 merge-finish.sh abort {branch}", file=sys.stderr, flush=True)
        print(f"再在阶段分支合入基线 {main}，解决冲突并完成审查，然后重新运行 merge-verify.sh {branch}",
              file=sys.stderr, flush=True)

    def find_stage(self):
        stages = []
        for path in self.runs.glob("*/state.json"):
            try:
                current = read_json(path)
            except FileNotFoundError:
                continue
            if current.get("branch") == self.branch:
                stages.append(path.parent.name)
        if len(stages) > 1:
            raise MergeError(f"分支对应多个阶段：{self.branch}")
        return stages[0] if stages else ""

    def state_access(self, action, op, *args):
        if self.stage.startswith(".") or any(c in self.stage for c in "/\\:\n\r\t"):
            raise MergeError(f"无效的阶段名称：{self.stage}")
        try:
            return state.access(action, self.runs, self.stage, op, *args)
        except (KeyError, ValueError, OSError) as error:
            raise MergeError(f"读取或写入阶段状态失败：{error}")
        except SystemExit as error:
            raise MergeError(code=error.code or 0)

    def mark(self, operation, value=""):
        if self.stage:
            self.state_access("_op", "merge-mark", operation, value)

    def gate(self):
        current = self.state_access("_get", "") if self.stage else {}
        if any(item in ("pending", "included") for item in current.get("addenda", {}).values()):
            print("合入阻断：仍有 pending 或 included 补充说明", flush=True)
            self.blocked = 1
        if any(item.get("status") == "open" for item in current.get("disputes", {}).values()):
            print(f"合入阻断：仍有 open 争议（disputes.sh list {self.stage}）", flush=True)
            self.blocked = 1
        if self.stage and self.candidate_tree:
            reviewed = "-" if current.get("review_in_progress") else current.get("reviewed_commit") or "-"
            target_tree = self.git_text("rev-parse", self.record["target"] + "^{tree}")
            reviewed_tree = self.git_text("rev-parse", "--verify", "-q", "--end-of-options",
                                          f"{reviewed}^{{tree}}", check=False, stderr=subprocess.DEVNULL)
            if reviewed_tree != target_tree:
                print(f"阶段候选内容需要补审（reviewed_commit={reviewed}）", flush=True)
                self.needs_delta_review = 1

    def changed_paths(self, parent):
        data = self.git("diff-tree", "--name-only", "--no-renames", "-r", "-z", parent,
                        self.candidate_tree, "--", check=True, stdout=subprocess.PIPE).stdout
        return {p.decode("utf-8", "backslashreplace") for p in data.split(b"\0") if p}

    def inspect_result(self):
        main_diff = self.changed_paths(self.record["main"])
        stage_diff = self.changed_paths(self.record["target"])
        conflicts = set(self.record.get("conflicts", []))
        auto_tree = self.record.get("auto_tree")
        manual = self.changed_paths(auto_tree) if auto_tree else set()
        for title, paths in (("合并结果与两侧都不同", main_diff & stage_diff),
                             ("合入阻断：未经审查的冲突路径", conflicts),
                             ("合入阻断：自动合并后被改动的路径", manual - conflicts)):
            for name in sorted(paths):
                print(f"{title}：{json.dumps(name, ensure_ascii=False)}", file=sys.stderr, flush=True)
        if stage_diff or conflicts:
            print("合并结果与阶段候选不同或含有冲突", flush=True)
            self.merge_differs = 1
        if conflicts or manual:
            self.blocked = 1
        if conflicts:
            self.conflict_guidance()

    def result_gates(self):
        if any(self.record.get(key) not in ("0", "skipped") for key in STEP_FIELDS):
            self.blocked = 1
        first = self.record.get("test_exit", "missing")
        if first == "missing":
            self.blocked = 1
        elif first not in ("0", "skipped"):
            if self.record.get("rerun_exit") == "0":
                self.rerun_approval = "required"
            else:
                self.blocked = 1

    def check_content(self):
        if (not self.match_pending() or self.git("diff", "--quiet").returncode
                or self.git_text("write-tree", check=False) != self.candidate_tree):
            self.journal.reset("")
            raise MergeError("验证期间待合入内容发生变化，已清除缓存检查结果，请核对后 --resume")

    def append_log(self, text):
        with self.log.open("ab") as log:
            log.write(text.encode("utf-8"))

    def step(self, name, command):
        exit_key = f"{name}_exit"
        code = self.record.get(exit_key, "")
        if not code:
            is_suite = name in ("test", "rerun")
            record_id = uuid.uuid4().hex if command and is_suite else ""
            fields = {"active_step": ""}
            code = "skipped"
            failures = "skipped"
            if command:
                suffix = f".{name}" + (f".{record_id}" if record_id else "")
                part = Path(str(self.log) + suffix)
                self.append_log(f"\n===== {name} 完整日志 {self.record['log']}{suffix} =====\n")
                self.journal.update(active_step=name)
                with part.open("wb") as output:
                    if is_suite:
                        result = self.lock_command("run", "full-suite", "--wait", "3600", "--",
                                                   self.bash, "-c", command,
                                                   stdout=output, stderr=subprocess.STDOUT)
                    else:
                        result = self.run([self.bash, "-c", command], stdout=output, stderr=subprocess.STDOUT)
                with part.open("rb") as output, self.log.open("ab") as log:
                    shutil.copyfileobj(output, log)
                self.check_content()
                code = str(self.status(result))
                if is_suite:
                    failures = 0
                    if code != "0":
                        failures = count_failures(part.read_text(encoding="utf-8", errors="replace"), int(code))
            if is_suite:
                fields.update({f"{name}_failures": str(failures), f"{name}_record": record_id})
            self.journal.update(**{exit_key: code}, **fields)
        print(f"{name}={code}", flush=True)

    def clear(self):
        self.lock_command("_release", self.lock, check=True)

    def describe_holder(self, expected):
        holder = self.journal.holder()
        branch = holder.get("branch")
        if branch:
            print(f"当前合入事务由分支 {branch}（阶段 {holder.get('stage') or '-'}）持有",
                  file=sys.stderr, flush=True)
            message = ("这是另一阶段的事务，请等待" if expected and expected != branch
                       else "请用 --resume 或 merge-finish.sh 处理当前事务")
        else:
            message = "另一项合入操作正在进行，请等待"
        print(message, file=sys.stderr, flush=True)

    def load(self):
        self.journal.load()
        self.branch, self.stage = self.record["branch"], self.record["stage"]

    def require_branch(self, expected):
        if expected and expected != self.branch:
            self.describe_holder(expected)
            raise MergeError("拒绝操作分支不匹配的合入事务")

    def missing_journal(self):
        raise MergeError("存在持久合入锁和 MERGE_HEAD，但缺少 transaction.json，无法核验合入。"
                         f"请运行 merge-finish.sh abort {shell_quote(self.branch)}。")

    def start(self, branch, recovering=False):
        self.branch = branch
        ref = f"refs/heads/{branch}"
        if not recovering and self.lock_dir.is_dir():
            self.describe_holder(branch)
            raise MergeError(code=75)
        if self.git("show-ref", "--verify", "--quiet", ref).returncode:
            raise MergeError(f"找不到本地分支：{branch}")
        head = self.git("symbolic-ref", "--quiet", "--short", "HEAD", stdout=subprocess.PIPE)
        if head.returncode:
            raise MergeError("主工作区处于游离 HEAD")
        main_branch = head.stdout.decode("utf-8", "surrogateescape").rstrip("\n")
        base_branch = os.environ["CL_BASE_BRANCH"]
        if main_branch != base_branch:
            raise MergeError(f"主工作区必须位于基线分支 {base_branch}（当前 {main_branch}）")
        if main_branch == branch:
            raise MergeError("不能合入主分支本身")
        if self.merge_head() or self.git_text("status", "--porcelain", check=False):
            raise MergeError("主工作区有未完成的合并或未提交的改动")
        main = self.git_text("rev-parse", "HEAD")
        worktree = ""
        for item in self.git_text("worktree", "list", "--porcelain", "-z").split("\0"):
            if item.startswith("worktree "):
                worktree = item[9:]
            if item == f"branch {ref}":
                break
        else:
            worktree = ""
        self.stage = self.find_stage()
        self.gate()
        if self.blocked:
            raise MergeError()
        log = f"{self.runs_path}/merge-{branch.replace('/', '-')}.log"
        record = dict(branch=branch, main_branch=main_branch, main=main, worktree=worktree,
                      stage=self.stage, log=log,
                      target="", tree="", finish="", prior_phase="", conflicts=[], auto_tree="")
        self.runs.mkdir(parents=True, exist_ok=True)
        if recovering:
            self.journal.recover(record)
        else:
            self.lock_command("_reserve", self.lock, json.dumps(record, ensure_ascii=False),
                              "merge-verify.sh", branch, check=True)
            self.journal.record = record
        self.log.write_bytes(b"")

    def prepare_target(self):
        if self.merge_head() or self.git_text("status", "--porcelain", check=False):
            raise MergeError("主工作区有事务外的改动")
        self.gate()
        if self.blocked:
            self.mark("abort", self.record["prior_phase"])
            self.clear()
            raise MergeError()
        if self.stage:
            if not self.record["prior_phase"]:
                self.journal.update(prior_phase=self.state_access("_get", "", "phase"))
            try:
                self.mark("start")
            except MergeError as error:
                if str(error):
                    print(error, file=sys.stderr, flush=True)
                self.clear()
                raise MergeError()
        if self.record["worktree"]:
            worktree = self.native_path(self.record["worktree"])
            if self.git_text("symbolic-ref", "--quiet", "--short", "HEAD",
                             worktree=worktree, check=False) != self.branch:
                raise MergeError("分支工作区已切换，请核对事务")
            if self.git_text("status", "--porcelain", worktree=worktree, check=False):
                added = self.git("add", "-A", worktree=worktree).returncode == 0
                if not added or self.git("commit", "-qm", f"wip: {self.branch}",
                                         worktree=worktree, identity=True).returncode:
                    self.mark("abort", self.record["prior_phase"])
                    self.clear()
                    raise MergeError("WIP 提交失败，合入已中止")
        target = self.git_text("rev-parse", "--verify", f"refs/heads/{self.branch}^{{commit}}")
        if not self.git("merge-base", "--is-ancestor", target, self.record["main"]).returncode:
            self.mark("abort", self.record["prior_phase"])
            self.clear()
            raise MergeError("目标提交已包含在主分支中")
        self.journal.update(target=target)

    def verify(self, expected, resume):
        if resume:
            if not self.journal.path.is_file() and self.lock_dir.is_dir():
                self.branch = self.journal.owner(local=True).get("branch", "")
                if not self.branch:
                    raise MergeError("没有可核对分支的事务记录")
                self.require_branch(expected)
                if self.merge_head():
                    self.missing_journal()
                self.start(self.branch, recovering=True)
            self.load()
            self.require_branch(expected)
        else:
            self.start(expected)

        if self.record["finish"]:
            raise MergeError(f"事务已进入收尾，请重试 merge-finish.sh {self.record['finish']}")
        if not self.match_main():
            raise MergeError("主工作区 HEAD 与事务记录不符")
        if not self.record["target"]:
            self.prepare_target()
        verified_tree = self.record["tree"]
        if not self.merge_head():
            if verified_tree or self.git_text("status", "--porcelain", check=False):
                raise MergeError("事务的合并状态已消失或主工作区存在改动，请核对 Git")
            if self.git("merge", "--no-ff", "--no-commit", self.record["target"], identity=True).returncode:
                if self.match_pending() and self.observe("conflict"):
                    self.conflict_guidance()
                raise MergeError("合并未完成，请核对 Git 输出")
            self.observe("clean")
        if not self.match_pending():
            raise MergeError("MERGE_HEAD 与待合入提交不符")
        self.require_auto_tree()
        if self.observe("resume") and self.git_text("ls-files", "-u", check=False):
            self.conflict_guidance()
            raise MergeError("还有未解决的合并冲突")
        if self.git("diff", "--quiet").returncode:
            self.journal.reset("")
            raise MergeError("主工作区有未暂存的改动，已清除缓存检查结果，请核对后 --resume")
        self.candidate_tree = self.git_text("write-tree")
        if self.candidate_tree != verified_tree or self.record.get("active_step"):
            self.journal.reset(self.candidate_tree)
            if verified_tree:
                self.append_log(f"\n===== 继续验证新的合并树 {self.candidate_tree} =====\n")
        for name in ("install", "typecheck", "format", "test"):
            self.step(name, os.environ[f"CL_{name.upper()}"])
        self.step("rerun", os.environ["CL_RERUN"] if self.record["test_exit"] not in ("0", "skipped") else "")
        self.first_failures = self.record.get("test_failures", "")
        self.rerun_failures = self.record.get("rerun_failures", "")
        print(f"验证日志：{self.record['log']}", flush=True)
        self.check_content()
        self.gate()
        self.inspect_result()
        self.result_gates()
        branch = shell_quote(self.branch)
        if self.blocked or self.needs_delta_review:
            print(f"请用 merge-finish.sh abort {branch} 结束事务", flush=True)
            raise MergeError()
        if self.rerun_approval == "required":
            print("首次全量失败、重跑通过。核对验证日志里的两次结果后，提交时写明证据和决定：", flush=True)
            print(f'  merge-finish.sh commit "<提交信息>" {branch} --approve-rerun "<证据和决定>"', flush=True)
        else:
            print("请用 merge-finish.sh commit 或 abort 结束事务", flush=True)

    def verify_summary(self, code, expected):
        if code and not self.needs_delta_review:
            self.blocked = 1
        holder = self.journal.holder().get("branch")
        summary(first_failures=self.first_failures, rerun_failures=self.rerun_failures,
                needs_delta_review=self.needs_delta_review, merge_differs=self.merge_differs,
                blocked=self.blocked, rerun_approval=self.rerun_approval,
                txn=int(bool(holder and (not expected or holder == expected))))

    def completed(self):
        intended = self.record.get("commit_oid", "")
        pending = self.merge_head()
        return (intended
                and self.git_text("symbolic-ref", "--quiet", "HEAD", check=False)
                == f"refs/heads/{self.record['main_branch']}"
                and self.git_text("rev-parse", "HEAD", check=False) == intended
                and self.git_text("rev-list", "--parents", "-n", "1", intended, check=False).split()[1:]
                == [self.record["main"], self.record["target"]]
                and self.git_text("rev-parse", f"{intended}^{{tree}}", check=False) == self.record["tree"]
                and pending in ("", self.record["target"]))

    def record_approval(self, reason):
        tree = self.record["tree"]
        first, rerun = (self.record.get(key, "missing") for key in ("test_record", "rerun_record"))
        self.append_log(f"\n===== 重跑批准 tree={tree} first={first} rerun={rerun} =====\n{reason}\n")
        if self.stage:
            self.state_access("_op", "merge-approve-rerun", tree, first, rerun, reason)

    def commit_candidate(self, message):
        args = (str(self.repo), str(self.journal.path), self.record["tree"], message, *self.identity)
        if self.stage:
            self.state_access("_op", "merge-commit", *args)
        else:
            # The legacy path has no stage lock or stage-specific gates.
            commit_verified = runpy.run_path(str(self.scripts / "ops" / "merge-commit.py"))["commit_verified"]
            try:
                commit_verified(*args)
            except (ValueError, subprocess.CalledProcessError) as error:
                raise MergeError(f"合入提交失败：{error}")

    def commit(self, message, approval):
        if self.record["finish"] == "abort":
            raise MergeError("正在撤销合并，请重试 merge-finish.sh abort")
        self.require_auto_tree()
        if self.record["finish"] != "commit" or not self.completed():
            if not self.record["target"] or not self.match_pending():
                raise MergeError("没有通过合入验证的 Git 合并，请先执行 merge-verify.sh --resume")
            self.observe("resume")
            if not self.record["tree"]:
                raise MergeError("合入验证尚未完成，请先执行 merge-verify.sh --resume")
            if self.git("diff", "--quiet").returncode:
                raise MergeError("主工作区有未暂存的改动")
            self.candidate_tree = self.git_text("write-tree")
            if self.candidate_tree != self.record["tree"]:
                raise MergeError("待提交内容已经变化，请重新执行 merge-verify.sh --resume")
            self.gate()
            self.inspect_result()
            self.result_gates()
            if self.blocked or self.needs_delta_review:
                raise MergeError("检查未放行，合入事务仍保留")
            if self.rerun_approval == "required":
                if not has_approval(approval):
                    raise MergeError('首次全量失败、重跑通过：提交时要加 --approve-rerun "<证据和决定>"，合入事务仍保留')
                self.record_approval(approval)
            self.journal.update(finish="commit")
            try:
                self.commit_candidate(message)
            except MergeError as error:
                if str(error):
                    print(error, file=sys.stderr, flush=True)
                if self.match_main():
                    self.journal.update(finish="", commit_oid="")
                raise MergeError("合并提交失败，事务仍保留")
            self.journal.record = read_json(self.journal.path)
            if not self.completed():
                raise MergeError("合并提交与验证记录不一致，请核对 Git")
        result = self.git_text("rev-parse", "HEAD")
        if self.merge_head():
            self.git("merge", "--quit", check=True)
        main = self.record["main"]
        self.mark("merged", f"{main} {result}")
        self.clear()
        print(f"合入完成：{result}", flush=True)
        summary(merged=result, verified_main=main)

    def abort(self):
        if self.record["finish"] == "commit" and self.completed():
            raise MergeError("合并已经提交，请重试 merge-finish.sh commit 以记录结果")
        if not self.match_main():
            raise MergeError("主工作区 HEAD 与事务记录不符，保留合入事务")
        if self.merge_head():
            if not self.match_pending():
                raise MergeError("MERGE_HEAD 与事务记录不符，保留合入事务")
            self.journal.update(finish="abort")
            self.git("merge", "--abort", check=True)
        else:
            if self.git("diff", "--cached", "--quiet").returncode:
                raise MergeError("主工作区仍有暂存改动，请核对 Git；合入事务仍保留")
            self.journal.update(finish="abort")
        self.mark("abort", self.record["prior_phase"])
        self.clear()
        print("合入事务已撤销", flush=True)
        summary(aborted=1)

    def finish(self, action, message, expected, approval):
        if not self.journal.path.is_file() and self.lock_dir.is_dir():
            self.branch = self.journal.owner(local=True).get("branch", "")
            if expected:
                if not self.branch:
                    raise MergeError("没有可核对分支的事务记录，拒绝撤销")
                self.require_branch(expected)
            if self.merge_head():
                if action != "abort" or not expected or not self.branch:
                    self.missing_journal()
                self.git("merge", "--abort", check=True)
            if action == "abort":
                self.stage = self.journal.owner(local=True).get("stage", "")
                if self.branch and self.stage and (self.runs / self.stage / "state.json").is_file():
                    self.mark("abort")
                self.clear()
                print("缺少事务日志的合入已撤销", flush=True)
                summary(aborted=1)
                return
        self.load()
        self.require_branch(expected)
        if action == "commit":
            self.commit(message, approval)
        else:
            self.abort()


def under_operation_lock(merge, mode, options, context):
    # lock.sh supervises the worker, including its Git and configured check processes.
    # Do not hold this lock while waiting for another branch's persistent transaction.
    worker = [sys.executable, "-B", Path(__file__).resolve(), mode, *context, "_locked"]
    if os.name == "nt":
        # Bash would otherwise convert user arguments such as commit messages.
        worker = [merge.bash, "-c", 'MSYS2_ARG_CONV_EXCL="*" exec "$@"', "_", *worker]
    if mode == "finish":
        code = merge.status(merge.lock_command("_run", merge.operation, "--", *worker, *options))
    else:
        deadline = time.monotonic() + options.wait

        def remaining():
            return f"{max(0, deadline - time.monotonic()):.3f}"

        call = ["--resume", options.branch] if options.resume else [options.branch]
        while True:
            wait = remaining()
            if not options.resume and wait != "0.000" and merge.lock_dir.is_dir():
                merge.describe_holder(options.branch)
                code = merge.status(merge.lock_command("_wait", merge.lock, wait))
                if code:
                    break
                wait = remaining()
            code = merge.status(merge.lock_command("_run", merge.operation, "--wait", wait,
                                                   "--", *worker, *call))
            if code != 75 or options.resume or remaining() == "0.000":
                break
    if code == 75:
        merge.describe_holder(options.branch)
        if mode == "verify":
            merge.verify_summary(code, options.branch)
    return code


def report_error(error):
    if str(error):
        print(error, file=sys.stderr, flush=True)
    return error.code if isinstance(error, MergeError) else 1


def main():
    sys.stdout.reconfigure(newline="\n")
    sys.stderr.reconfigure(newline="\n")
    os.environ.pop("MSYS2_ARG_CONV_EXCL", None)
    mode, *context = sys.argv[1:6]
    args = sys.argv[6:]
    merge = Merge(*context)
    os.chdir(str(merge.repo))
    if args[:1] == ["_locked"] and os.environ.get("CL_LOCK_ACTIVE") == merge.operation:
        if mode == "finish":
            merge.finish(*args[1:])
        else:
            resume = args[1] == "--resume"
            expected = args[2] if resume else args[1]
            code = 1
            try:
                merge.verify(expected, resume)
                code = 0
            except (MergeError, OSError, ValueError) as error:
                code = report_error(error)
            finally:
                merge.verify_summary(code, expected)
            return code
        return 0
    options = parse_verify(args) if mode == "verify" else parse_finish(args)
    return under_operation_lock(merge, mode, options, context)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (MergeError, OSError, ValueError) as error:
        sys.exit(report_error(error))
