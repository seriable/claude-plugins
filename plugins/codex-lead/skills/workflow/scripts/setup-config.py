"""Inspect Codex TOML and update only the feature used by this plugin."""

import copy
from datetime import datetime
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile

try:
    import tomllib
except ImportError:
    tomllib = None

KEY = r"""(?:[A-Za-z0-9_-]+|"[^"\\\x00-\x1f]*"|'[^'\x00-\x1f]*')"""
KEY_PATH = KEY + rf"(?:[ \t]*\.[ \t]*{KEY})*"
HEADER = re.compile(rf"^[ \t]*\[({KEY_PATH})\][ \t]*(?:#.*)?$")
ITEM = re.compile(rf"^[ \t]*({KEY_PATH})[ \t]*=[ \t]*(.*)$")
BOOL = re.compile(r"^(true|false)[ \t]*(?:#.*)?$")
SIMPLE_STRING = re.compile(r'''^("[^"\\\x00-\x1f]*"|'[^'\x00-\x1f]*')[ \t]*(?:#.*)?$''')
FEATURE = ("features", "multi_agent_v2")


def key_path(text):
    return tuple(words[1:-1] if words[0] in "\"'" else words
                 for words in re.findall(KEY, text))


def scan_sandbox_mode(text):
    for line in text.splitlines():
        if line.lstrip(" \t").startswith("["):
            break
        item = ITEM.fullmatch(line)
        if item and key_path(item[1]) == ("sandbox_mode",):
            match = SIMPLE_STRING.fullmatch(item[2])
            return match[1][1:-1] if match else None
        if item and item[2].startswith(('"""', "'" * 3)):
            break
    return None


def update(text, data):
    expected = copy.deepcopy(data)
    features = expected.setdefault("features", {})
    if not isinstance(features, dict):
        raise ValueError("features 不是 TOML 表")
    if "multi_agent_v2" in features and not isinstance(features["multi_agent_v2"], bool):
        raise ValueError("multi_agent_v2 不是布尔值")
    if features.get("multi_agent_v2") is True:
        return text
    already_defined = "multi_agent_v2" in features
    features["multi_agent_v2"] = True

    lines = text.splitlines(keepends=True)
    newline = "\r\n" if "\r\n" in text else "\n"
    table = ()
    feature_headers = []
    locations = []
    for index, line in enumerate(lines):
        body = line.rstrip("\r\n")
        header = HEADER.fullmatch(body)
        if header:
            table = key_path(header[1])
            if table == FEATURE[:1]:
                feature_headers.append(index)
        elif body.lstrip().startswith("["):
            table = None
        elif table is not None:
            item = ITEM.fullmatch(body)
            if item and table + key_path(item[1]) == FEATURE:
                boolean = BOOL.fullmatch(item[2])
                if boolean:
                    locations.append((index, item.start(2), len(boolean[1])))

    if already_defined:
        if len(locations) != 1:
            raise ValueError("无法定位可安全替换的 multi_agent_v2 键")
        index, start, length = locations[0]
        lines[index] = lines[index][:start] + "true" + lines[index][start + length:]
        candidate = "".join(lines)
    elif len(feature_headers) == 1:
        index = feature_headers[0]
        if not lines[index].endswith("\n"):
            lines[index] += newline
        lines.insert(index + 1, "multi_agent_v2 = true" + newline)
        candidate = "".join(lines)
    elif not feature_headers and "features" in data:
        candidate = "features.multi_agent_v2 = true" + newline + text
    elif not feature_headers:
        separator = (newline if text.endswith("\n") else newline * 2) if text else ""
        candidate = text + separator + "[features]" + newline + "multi_agent_v2 = true" + newline
    else:
        raise ValueError("无法定位唯一的 features 表")
    if tomllib.loads(candidate) != expected:
        raise ValueError("修改将影响其他 TOML 设置")
    return candidate


def publish(path, text, existed):
    path = path.resolve()
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as handle:
        temporary = Path(handle.name)
        try:
            handle.write(text.encode("utf-8"))
            handle.close()
            if existed:
                shutil.copymode(path, temporary)
                backup = path.with_name(path.name + datetime.now().strftime(".bak-%Y%m%d%H%M%S%f"))
                shutil.copy2(path, backup)
            os.replace(temporary, path)
        finally:
            if temporary.exists():
                temporary.unlink()


def report_sandbox(mode):
    print(f'Codex 全局 sandbox_mode："{mode}"' if isinstance(mode, str) else "Codex 全局 sandbox_mode：（未设置）")
    if mode == "danger-full-access":
        print("早期版本的本插件曾写入此项，本插件已不再需要它。如需恢复沙箱，请删除该行或从 config.toml.bak-* 备份恢复。")


def main(path, apply):
    existed = path.is_file()
    try:
        text = path.read_bytes().decode("utf-8") if existed else ""
        if tomllib is None:
            report_sandbox(scan_sandbox_mode(text))
            print("MISS: 缺少 tomllib。请在文件顶层手动设置 `features.multi_agent_v2 = true`（已有 [features] 时在其中写 `multi_agent_v2 = true`）。")
            return 0
        data = tomllib.loads(text)
    except (OSError, ValueError) as error:
        if tomllib is None:
            print(f"MISS: 无法读取配置（{error}）。请手动设置 `features.multi_agent_v2 = true`。")
            return 0
        print(f"无法核对 Codex 配置（{error}）。请手动设置 `features.multi_agent_v2 = true`（已有 [features] 时在其中写 `multi_agent_v2 = true`）。", file=sys.stderr)
        return 1

    report_sandbox(data.get("sandbox_mode"))
    if apply:
        try:
            candidate = update(text, data)
            if candidate != text:
                publish(path, candidate, existed)
                print(f"已更新 Codex 子代理设置：{path}")
            data = tomllib.loads(candidate)
        except (OSError, ValueError) as error:
            print(f"无法安全更新 Codex 配置（{error}）。请手动设置 `features.multi_agent_v2 = true`（已有 [features] 时在其中写 `multi_agent_v2 = true`）。", file=sys.stderr)
            return 1

    features = data.get("features")
    if isinstance(features, dict) and features.get("multi_agent_v2") is True:
        print("Codex 子代理已启用")
    else:
        print("Codex 子代理未启用，请运行 setup.sh --apply")
    return 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1]), sys.argv[2] == "1"))
